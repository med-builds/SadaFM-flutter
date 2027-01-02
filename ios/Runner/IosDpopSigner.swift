import CryptoKit
import Foundation
import Security

/// Hardware-backed RFC 9449 DPoP ES256 signer using iOS Keychain P-256 keys.
final class IosDpopSigner: DpopSignerHostApi {
    private let keyTag = "com.sadafm.mobile.dpop.p256".data(using: .utf8)!

    func ensureKeyPair(completion: @escaping (Result<String, Error>) -> Void) {
        do {
            let privateKey = try getOrCreatePrivateKey()
            let jkt = try computeJwkThumbprint(for: privateKey)
            completion(.success(jkt))
        } catch {
            completion(.failure(error))
        }
    }

    func signDpopProof(
        method: String,
        url: String,
        accessToken: String,
        nonce: String?,
        completion: @escaping (Result<String, Error>) -> Void
    ) {
        do {
            let privateKey = try getOrCreatePrivateKey()
            let (xB64, yB64) = try extractEcCoords(from: privateKey)

            let jwk: [String: Any] = [
                "kty": "EC",
                "crv": "P-256",
                "x": xB64,
                "y": yB64,
            ]
            let header: [String: Any] = [
                "typ": "dpop+jwt",
                "alg": "ES256",
                "jwk": jwk,
            ]

            let athDigest = SHA256.hash(data: Data(accessToken.utf8))
            var payload: [String: Any] = [
                "jti": UUID().uuidString,
                "htm": method.uppercased(),
                "htu": stripQueryAndFragment(url),
                "iat": Int(Date().timeIntervalSince1970),
                "ath": base64Url(Data(athDigest)),
            ]
            if let nonce, !nonce.isEmpty {
                payload["nonce"] = nonce
            }

            let headerData = try JSONSerialization.data(withJSONObject: header)
            let payloadData = try JSONSerialization.data(withJSONObject: payload)
            let signingInput = "\(base64Url(headerData)).\(base64Url(payloadData))"

            var cfError: Unmanaged<CFError>?
            guard let derSig = SecKeyCreateSignature(
                privateKey,
                .ecdsaSignatureMessageX962SHA256,
                Data(signingInput.utf8) as CFData,
                &cfError
            ) as Data? else {
                throw cfError!.takeRetainedValue() as Error
            }

            let ecdsaSig = try P256.Signing.ECDSASignature(derRepresentation: derSig)
            let joseSig = ecdsaSig.rawRepresentation
            completion(.success("\(signingInput).\(base64Url(joseSig))"))
        } catch {
            completion(.failure(error))
        }
    }

    func clearKeyPair(completion: @escaping (Result<Void, Error>) -> Void) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: keyTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
        ]
        SecItemDelete(query as CFDictionary)
        completion(.success(()))
    }

    private func getOrCreatePrivateKey() throws -> SecKey {
        let query: [String: Any] = [
            kSecClass as String: kSecClassKey,
            kSecAttrApplicationTag as String: keyTag,
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecReturnRef as String: true,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecSuccess, let existing = item {
            return existing as! SecKey
        }

        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: keyTag,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ],
        ]
        var error: Unmanaged<CFError>?
        guard let created = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw error!.takeRetainedValue() as Error
        }
        return created
    }

    private func extractEcCoords(from privateKey: SecKey) throws -> (String, String) {
        guard let publicKey = SecKeyCopyPublicKey(privateKey) else {
            throw NSError(domain: "IosDpopSigner", code: -1, userInfo: nil)
        }
        var error: Unmanaged<CFError>?
        guard let raw = SecKeyCopyExternalRepresentation(publicKey, &error) as Data?,
              raw.count == 65, raw[0] == 0x04 else {
            throw error?.takeRetainedValue() as Error? ?? NSError(domain: "IosDpopSigner", code: -2, userInfo: nil)
        }
        let x = raw.subdata(in: 1..<33)
        let y = raw.subdata(in: 33..<65)
        return (base64Url(x), base64Url(y))
    }

    private func computeJwkThumbprint(for privateKey: SecKey) throws -> String {
        let (xB64, yB64) = try extractEcCoords(from: privateKey)
        let canonical = "{\"crv\":\"P-256\",\"kty\":\"EC\",\"x\":\"\(xB64)\",\"y\":\"\(yB64)\"}"
        let digest = SHA256.hash(data: Data(canonical.utf8))
        return base64Url(Data(digest))
    }

    private func stripQueryAndFragment(_ url: String) -> String {
        let noFragment = url.split(separator: "#", maxSplits: 1).first.map(String.init) ?? url
        return noFragment.split(separator: "?", maxSplits: 1).first.map(String.init) ?? noFragment
    }

    private func base64Url(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
