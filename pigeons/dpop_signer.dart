import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/core/auth/dpop_signer.g.dart',
    kotlinOut:
        'android/app/src/main/kotlin/com/sadafm/mobile/DpopSigner.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.sadafm.mobile'),
    swiftOut: 'ios/Runner/DpopSigner.g.swift',
  ),
)
/// Hardware-backed non-exportable P-256 key custody for RFC 9449 DPoP.
///
/// iOS: Secure Enclave / Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
/// Android: AndroidKeyStore (`PURPOSE_SIGN`, `DIGEST_SHA256`, `secp256r1`).
@HostApi()
abstract class DpopSignerHostApi {
  /// Ensures a P-256 keypair exists in hardware storage and returns its
  /// RFC 7638 JWK thumbprint (`jkt`) for verifying `cnf.jkt` on access tokens.
  @asyncCallback
  String ensureKeyPair();

  /// Signs a fresh RFC 9449 DPoP JWT proof (`typ: dpop+jwt`, `alg: ES256`,
  /// embedded public `jwk`, fresh `jti`, current `iat`, `htm`, `htu`, `ath`,
  /// and optional server-issued `nonce`).
  @asyncCallback
  String signDpopProof({
    required String method,
    required String url,
    required String accessToken,
    String? nonce,
  });

  /// Deletes the hardware keypair on logout or account switch.
  @asyncCallback
  void clearKeyPair();
}
