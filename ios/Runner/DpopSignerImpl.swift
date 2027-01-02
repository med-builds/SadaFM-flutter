import CryptoKit
import Foundation
import Security

/// Hardware-backed RFC 9449 DPoP signer for iOS.
/// Uses Secure Enclave on physical devices and falls back to Keychain on Simulator.
final class DpopSignerImpl: NSObject, DpopSignerHostApi {
  private let keyTag = "com.sadafm.mobile.dpop.p256".data(using: .utf8)!
  private let cryptoQueue = DispatchQueue(label: "com.sadafm.mobile.dpop", qos: .userInitiated)

  func ensureKeyPair(completion: @escaping (Result<String, Error>) -> Void) {
    cryptoQueue.async {
      let result: Result<String, Error> = Result {
        let privateKey = try self.loadOrCreatePrivateKey()
        let (x, y) = try self.extractPublicKeyCoordinates(from: privateKey)
        return self.computeJwkThumbprint(x: x, y: y)
      }
      DispatchQueue.main.async { completion(result) }
    }
  }

  func signDpopProof(
    method: String,
    url: String,
    accessToken: String,
    nonce: String?,
    completion: @escaping (Result<String, Error>) -> Void
  ) {
    cryptoQueue.async {
      let result: Result<String, Error> = Result {
      let privateKey = try self.loadOrCreatePrivateKey()
      let (x, y) = try extractPublicKeyCoordinates(from: privateKey)
      let htu = try normalizeHtu(url)

      let header: [String: Any] = [
        "typ": "dpop+jwt",
        "alg": "ES256",
        "jwk": [
          "kty": "EC",
          "crv": "P-256",
          "x": x,
          "y": y,
        ],
      ]

      var payload: [String: Any] = [
        "jti": UUID().uuidString.lowercased(),
        "htm": method.uppercased(),
        "htu": htu,
        "iat": Int(Date().timeIntervalSince1970),
        "ath": sha256Base64Url(Data(accessToken.utf8)),
      ]
      if let nonce, !nonce.isEmpty {
        payload["nonce"] = nonce
      }

      let headerB64 = try jsonBase64Url(header)
      let payloadB64 = try jsonBase64Url(payload)
      let signingInput = "\(headerB64).\(payloadB64)"

      var signError: Unmanaged<CFError>?
      guard
        let derSig = SecKeyCreateSignature(
          privateKey,
          .ecdsaSignatureMessageX962SHA256,
          Data(signingInput.utf8) as CFData,
          &signError
        ) as Data?
      else {
        throw signError?.takeRetainedValue()
          ?? NSError(domain: "DpopSigner", code: -1, userInfo: [NSLocalizedDescriptionKey: "Signing failed"])
      }

      let rawSig = try derToP1363(derSig, componentSize: 32)
      return "\(signingInput).\(self.base64UrlEncode(rawSig))"
      }
      DispatchQueue.main.async { completion(result) }
    }
  }

  func clearKeyPair(completion: @escaping (Result<Void, Error>) -> Void) {
    cryptoQueue.async {
      let query: [String: Any] = [
        kSecClass as String: kSecClassKey,
        kSecAttrApplicationTag as String: self.keyTag,
        kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      ]
      let status = SecItemDelete(query as CFDictionary)
      let result: Result<Void, Error> = (status == errSecSuccess || status == errSecItemNotFound)
        ? .success(())
        : .failure(
            NSError(
              domain: "DpopSigner",
              code: Int(status),
              userInfo: [NSLocalizedDescriptionKey: "Failed to delete DPoP key (\(status))"]
            )
          )
      DispatchQueue.main.async { completion(result) }
    }
  }

  // MARK: - Keychain / Secure Enclave

  private func loadOrCreatePrivateKey() throws -> SecKey {
    let query: [String: Any] = [
      kSecClass as String: kSecClassKey,
      kSecAttrApplicationTag as String: keyTag,
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecReturnRef as String: true,
    ]
    var item: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &item)
    if status == errSecSuccess, let existing = item {
      return (existing as! SecKey)
    }

    // Try Secure Enclave first; fall back to Keychain on Simulator or unsupported devices.
    if let enclaveKey = try? createPrivateKey(useSecureEnclave: true) {
      return enclaveKey
    }
    return try createPrivateKey(useSecureEnclave: false)
  }

  private func createPrivateKey(useSecureEnclave: Bool) throws -> SecKey {
    var accessError: Unmanaged<CFError>?
    let flags: SecAccessControlCreateFlags = useSecureEnclave ? [.privateKeyUsage] : []
    guard
      let access = SecAccessControlCreateWithFlags(
        kCFAllocatorDefault,
        kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        flags,
        &accessError
      )
    else {
      throw accessError!.takeRetainedValue()
    }

    var attributes: [String: Any] = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeySizeInBits as String: 256,
      kSecPrivateKeyAttrs as String: [
        kSecAttrIsPermanent as String: true,
        kSecAttrApplicationTag as String: keyTag,
        kSecAttrAccessControl as String: access,
      ],
    ]
    if useSecureEnclave {
      attributes[kSecAttrTokenID as String] = kSecAttrTokenIDSecureEnclave
    }

    var keyError: Unmanaged<CFError>?
    guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &keyError) else {
      throw keyError!.takeRetainedValue()
    }
    return key
  }

  /// Extracts Base64URL-encoded X and Y coordinates from the 65-byte uncompressed X9.63 public key.
  private func extractPublicKeyCoordinates(from privateKey: SecKey) throws -> (String, String) {
    guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
      throw NSError(domain: "DpopSigner", code: -2, userInfo: [NSLocalizedDescriptionKey: "Missing public key"])
    }
    var exportError: Unmanaged<CFError>?
    guard let raw = SecKeyCopyExternalRepresentation(publicKey, &exportError) as Data? else {
      throw exportError!.takeRetainedValue()
    }
    guard raw.count == 65, raw[0] == 0x04 else {
      throw NSError(domain: "DpopSigner", code: -3, userInfo: [NSLocalizedDescriptionKey: "Unexpected EC public key format"])
    }
    let x = base64UrlEncode(raw.subdata(in: 1..<33))
    let y = base64UrlEncode(raw.subdata(in: 33..<65))
    return (x, y)
  }

  // MARK: - RFC 7638 / RFC 9449 Helpers

  private func computeJwkThumbprint(x: String, y: String) -> String {
    // Lexicographical key order required by RFC 7638.
    let canonical = "{\"crv\":\"P-256\",\"kty\":\"EC\",\"x\":\"\(x)\",\"y\":\"\(y)\"}"
    return sha256Base64Url(Data(canonical.utf8))
  }

  private func normalizeHtu(_ rawUrl: String) throws -> String {
    guard var components = URLComponents(string: rawUrl) else {
      throw NSError(domain: "DpopSigner", code: -4, userInfo: [NSLocalizedDescriptionKey: "Invalid URL for htu"])
    }
    components.query = nil
    components.fragment = nil
    guard let normalized = components.string else {
      throw NSError(domain: "DpopSigner", code: -5, userInfo: [NSLocalizedDescriptionKey: "Failed to build htu"])
    }
    return normalized
  }

  private func sha256Base64Url(_ data: Data) -> String {
    let digest = SHA256.hash(data: data)
    return base64UrlEncode(Data(digest))
  }

  private func jsonBase64Url(_ object: [String: Any]) throws -> String {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    return base64UrlEncode(data)
  }

  private func base64UrlEncode(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }

  /// Converts ASN.1 DER ECDSA signature (`30 len 02 rLen r 02 sLen s`) to 64-byte IEEE P1363 `R || S`.
  private func derToP1363(_ der: Data, componentSize: Int) throws -> Data {
    let bytes = [UInt8](der)
    guard bytes.count >= 8, bytes[0] == 0x30 else {
      throw NSError(domain: "DpopSigner", code: -6, userInfo: [NSLocalizedDescriptionKey: "Invalid DER signature"])
    }
    var index = 1
    if bytes[index] & 0x80 != 0 {
      let lengthBytes = Int(bytes[index] & 0x7F)
      index += 1 + lengthBytes
    } else {
      index += 1
    }

    func readInt() throws -> Data {
      guard index + 2 <= bytes.count, bytes[index] == 0x02 else {
        throw NSError(domain: "DpopSigner", code: -7, userInfo: [NSLocalizedDescriptionKey: "Invalid DER integer"])
      }
      index += 1
      let len = Int(bytes[index])
      index += 1
      guard index + len <= bytes.count else {
        throw NSError(domain: "DpopSigner", code: -8, userInfo: [NSLocalizedDescriptionKey: "Truncated DER integer"])
      }
      var slice = Array(bytes[index..<(index + len)])
      index += len
      while slice.count > componentSize && slice.first == 0x00 {
        slice.removeFirst()
      }
      if slice.count > componentSize {
        throw NSError(domain: "DpopSigner", code: -9, userInfo: [NSLocalizedDescriptionKey: "DER integer overflow"])
      }
      if slice.count < componentSize {
        slice = Array(repeating: 0x00, count: componentSize - slice.count) + slice
      }
      return Data(slice)
    }

    let r = try readInt()
    let s = try readInt()
    return r + s
  }
}
