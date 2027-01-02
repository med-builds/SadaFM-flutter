import 'dpop_auth_service.dart';
import 'dpop_signer.g.dart';

/// Bridges the Pigeon-generated `DpopSignerHostApi` into `DpopSigner`.
final class PigeonDpopSigner implements DpopSigner {
  PigeonDpopSigner({DpopSignerHostApi? hostApi})
      : _hostApi = hostApi ?? DpopSignerHostApi();

  final DpopSignerHostApi _hostApi;

  @override
  Future<String> ensureKeyPair() => _hostApi.ensureKeyPair();

  @override
  Future<String> signDpopProof({
    required String method,
    required String url,
    required String accessToken,
    String? nonce,
  }) {
    return _hostApi.signDpopProof(
      method: method,
      url: url,
      accessToken: accessToken,
      nonce: nonce,
    );
  }

  @override
  Future<void> clearKeyPair() => _hostApi.clearKeyPair();
}
