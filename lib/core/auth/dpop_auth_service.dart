import 'package:auth0_flutter/auth0_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import 'auth_token.dart';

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
    this.isRestoring = false,
  });

  const AuthSessionState.unauthenticated() : this(isAuthenticated: false);
  const AuthSessionState.restoring()
    : this(isAuthenticated: false, isRestoring: true);

  final bool isAuthenticated;
  final String? userId;
  final bool isRestoring;
}

/// Auth0 owns PKCE, token renewal, credential storage, and the DPoP key pair.
/// The same key used at the token endpoint must sign every resource request.
final class DpopAuthService {
  DpopAuthService({required AppConfig config, Auth0? auth0})
    : _config = config,
      _auth0 =
          auth0 ??
          Auth0(config.auth0Domain, config.auth0ClientId, useDPoP: true);

  final AppConfig _config;
  final Auth0 _auth0;
  String? _userId;
  String? get userId => _userId;

  static const _dpopChannel = MethodChannel('auth0.com/auth0_flutter/dpop');

  Future<String?> restore() async {
    if (!await _auth0.credentialsManager.hasValidCredentials()) return null;
    final credentials = await _auth0.credentialsManager.credentials();
    try {
      return _userId = requireSadaUserId(
        credentials.tokenType,
        credentials.accessToken,
        SadaAuthConstants.userIdClaim,
      );
    } on StateError {
      await clearLocalSession();
      return null;
    }
  }

  Future<String> login({String? uiLocale}) async {
    final credentials = await _auth0
        .webAuthentication(scheme: SadaAuthConstants.auth0Scheme)
        .login(
          audience: _config.auth0Audience,
          scopes: SadaAuthConstants.apiScopes.split(' ').toSet(),
          parameters: {if (uiLocale != null) 'ui_locales': uiLocale},
        );
    try {
      return _userId = requireSadaUserId(
        credentials.tokenType,
        credentials.accessToken,
        SadaAuthConstants.userIdClaim,
      );
    } on StateError {
      await clearLocalSession();
      rethrow;
    }
  }

  Future<DpopAuthHeaders> buildAuthHeaders({
    required String method,
    required String url,
    bool forceRefresh = false,
    String? expectedUserId,
  }) async {
    final userId = expectedUserId ?? _userId;
    if (userId == null || userId != _userId) {
      throw StateError('Sign in required.');
    }
    if (!_config.isTrustedApiUri(Uri.parse(url))) {
      throw StateError('Untrusted API URL.');
    }
    final credentials = forceRefresh
        ? await _auth0.credentialsManager.renewCredentials()
        : await _auth0.credentialsManager.credentials();
    if (requireSadaUserId(
              credentials.tokenType,
              credentials.accessToken,
              SadaAuthConstants.userIdClaim,
            ) !=
            userId ||
        _userId != userId) {
      throw StateError('Account changed.');
    }

    final Map<String, String> headers;
    if (defaultTargetPlatform == TargetPlatform.android) {
      // auth0_flutter 3.2.0's Android handler requires account/user-agent
      // metadata that its public DPoP channel currently omits. Keep the
      // workaround at this boundary, as in the verified backend branch.
      final result = await _dpopChannel.invokeMapMethod<String, String>(
        'dpop#getDPoPHeaders',
        {
          '_account': {
            'domain': _config.auth0Domain,
            'clientId': _config.auth0ClientId,
          },
          '_userAgent': {'name': 'auth0-flutter', 'version': '3.2.0'},
          'url': url,
          'method': method.toUpperCase(),
          'accessToken': credentials.accessToken,
          'tokenType': credentials.tokenType,
        },
      );
      headers = result ?? const {};
    } else {
      headers = await _auth0.getDPoPHeaders(
        url: url,
        method: method.toUpperCase(),
        accessToken: credentials.accessToken,
        tokenType: credentials.tokenType,
      );
    }
    final normalized = headers.map(
      (key, value) => MapEntry(key.toLowerCase(), value),
    );
    final authorization = normalized['authorization'];
    final proof = normalized['dpop'];
    if (_userId != userId ||
        authorization == null ||
        authorization != 'DPoP ${credentials.accessToken}' ||
        proof == null ||
        proof.isEmpty) {
      throw StateError('A DPoP-bound account session is required.');
    }
    return DpopAuthHeaders(authorization: authorization, dpop: proof);
  }

  Future<void> clearLocalSession() async {
    _userId = null;
    // SDK 3.2.0 clears credentials and the underlying DPoP key together.
    await _auth0.credentialsManager.clearAll();
  }

  Future<void> logout() async {
    _userId = null;
    try {
      await _auth0
          .webAuthentication(scheme: SadaAuthConstants.auth0Scheme)
          .logout();
    } finally {
      await clearLocalSession();
    }
  }
}

final dpopAuthServiceProvider = Provider<DpopAuthService>((ref) {
  return DpopAuthService(config: ref.watch(appConfigProvider));
});

final class AuthSessionNotifier extends Notifier<AuthSessionState> {
  @override
  AuthSessionState build() => const AuthSessionState.restoring();

  void setAuthenticated(String userId) {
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
