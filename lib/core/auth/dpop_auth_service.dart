import 'dart:convert';
import 'package:auth0_flutter/auth0_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../config/app_config.dart';

/// Interface implemented by the Pigeon-generated `DpopSignerHostApi`.
abstract interface class DpopSigner {
  Future<String> ensureKeyPair();
  Future<String> signDpopProof({
    required String method,
    required String url,
    required String accessToken,
    String? nonce,
  });
  Future<void> clearKeyPair();
}

final class DpopAuthHeaders {
  const DpopAuthHeaders({required this.authorization, required this.dpop});

  final String authorization;
  final String dpop;

  Map<String, String> toHeaderMap() => {
        'Authorization': authorization,
        'DPoP': dpop,
      };
}

final class AuthSessionState {
  const AuthSessionState({
    required this.isAuthenticated,
    this.userId,
  });

  const AuthSessionState.unauthenticated()
      : isAuthenticated = false,
        userId = null;

  final bool isAuthenticated;
  final String? userId;
}

/// Manages Auth0 PKCE credentials + hardware-backed RFC 9449 DPoP proof signing.
final class DpopAuthService {
  DpopAuthService({
    required AppConfig config,
    required DpopSigner signer,
    FlutterSecureStorage? secureStorage,
  })  : _config = config,
        _signer = signer,
        _auth0 = Auth0(config.auth0Domain, config.auth0ClientId),
        _storage = secureStorage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(
                accessibility: KeychainAccessibility.first_unlock_this_device,
              ),
              aOptions: AndroidOptions(migrateWithBackup: true),
            );

  final AppConfig _config;
  final DpopSigner _signer;
  final Auth0 _auth0;
  final FlutterSecureStorage _storage;

  String? _cachedAccessToken;
  String? _lastServerNonce;

  Future<bool> hasValidSession() => _auth0.credentialsManager.hasValidCredentials();

  Future<String?> login() async {
    await _signer.ensureKeyPair();
    final credentials = await _auth0.webAuthentication().login(
      audience: _config.auth0Audience,
      scopes: SadaAuthConstants.apiScopes.split(' ').toSet(),
    );
    _cachedAccessToken = credentials.accessToken;
    return _extractUserId(credentials);
  }

  Future<DpopAuthHeaders> buildAuthHeaders({
    required String method,
    required String url,
    bool forceRefresh = false,
    String? nonceOverride,
  }) async {
    final token = await _resolveDpopBoundToken(forceRefresh: forceRefresh);
    final nonce = nonceOverride ?? _lastServerNonce;
    final proof = await _signer.signDpopProof(
      method: method.toUpperCase(),
      url: url,
      accessToken: token,
      nonce: nonce,
    );
    return DpopAuthHeaders(
      authorization: 'DPoP $token',
      dpop: proof,
    );
  }

  void updateServerNonce(String? nonce) {
    if (nonce != null && nonce.isNotEmpty) {
      _lastServerNonce = nonce;
    }
  }

  Future<void> logout() async {
    _cachedAccessToken = null;
    _lastServerNonce = null;
    await _auth0.credentialsManager.clearCredentials();
    await _signer.clearKeyPair();
    await _storage.deleteAll();
  }

  Future<String> _resolveDpopBoundToken({required bool forceRefresh}) async {
    if (!forceRefresh &&
        _cachedAccessToken != null &&
        _hasCnfJkt(_cachedAccessToken!)) {
      return _cachedAccessToken!;
    }

    final credentials = await _auth0.credentialsManager.credentials(
      minTtl: forceRefresh ? 3600 : 60,
    );
    final token = credentials.accessToken;
    if (token.isEmpty || !_hasCnfJkt(token)) {
      throw StateError(
        'Auth0 did not return a DPoP-bound token (missing cnf.jkt). Sign in again.',
      );
    }
    _cachedAccessToken = token;
    return token;
  }

  /// Mirrors `hasCnfJkt()` in `src/app/core/auth/dpop-headers.ts`.
  bool _hasCnfJkt(String accessToken) {
    try {
      final parts = accessToken.split('.');
      if (parts.length < 2) return false;
      final normalized = base64Url.normalize(parts[1]);
      final claims = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (claims is! Map) return false;
      final cnf = claims['cnf'];
      return cnf is Map && cnf['jkt'] is String && (cnf['jkt'] as String).isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  String? _extractUserId(Credentials credentials) {
    final custom = credentials.user.customClaims?[SadaAuthConstants.userIdClaim];
    return custom is String && custom.isNotEmpty ? custom : credentials.user.sub;
  }
}

/// Override this provider in `ProviderScope` with the Pigeon-generated `DpopSignerHostApi` adapter.
final dpopSignerProvider = Provider<DpopSigner>((ref) {
  throw UnimplementedError(
    'Provide a DpopSigner backed by the Pigeon-generated DpopSignerHostApi.',
  );
});

final dpopAuthServiceProvider = Provider<DpopAuthService>((ref) {
  return DpopAuthService(
    config: ref.watch(appConfigProvider),
    signer: ref.watch(dpopSignerProvider),
  );
});

final class AuthSessionNotifier extends Notifier<AuthSessionState> {
  @override
  AuthSessionState build() => const AuthSessionState.unauthenticated();

  void setAuthenticated(String? userId) {
    state = AuthSessionState(isAuthenticated: true, userId: userId);
  }

  void clear() {
    state = const AuthSessionState.unauthenticated();
  }
}

final authSessionProvider =
    NotifierProvider<AuthSessionNotifier, AuthSessionState>(
  AuthSessionNotifier.new,
);
