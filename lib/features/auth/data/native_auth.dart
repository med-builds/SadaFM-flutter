import 'dart:io';

import 'package:auth0_flutter/auth0_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sadafm_mobile/core/network/service_origin.dart';

class MobileConfiguration {
  const MobileConfiguration(
    this.domain,
    this.clientId,
    this.audience,
    this.userOrigin,
    this.roomOrigin, {
    this.localDevelopment = false,
    this.klipyApiKey = '',
  });
  const MobileConfiguration.environment()
    : this(
        const String.fromEnvironment(
          'AUTH0_DOMAIN',
          defaultValue: 'dev-fffl5f080xabhazz.us.auth0.com',
        ),
        const String.fromEnvironment('AUTH0_NATIVE_CLIENT_ID'),
        const String.fromEnvironment(
          'AUTH0_AUDIENCE',
          defaultValue: 'https://api.jtalk.app',
        ),
        const String.fromEnvironment(
          'USER_API_ORIGIN',
          defaultValue: 'https://sadafm.com',
        ),
        const String.fromEnvironment(
          'LIVE_API_ORIGIN',
          defaultValue: 'https://sadafm.com',
        ),
        localDevelopment: const bool.fromEnvironment('LOCAL_DEVELOPMENT'),
        klipyApiKey: const String.fromEnvironment('KLIPY_API_KEY'),
      );

  final String domain, clientId, audience, userOrigin, roomOrigin;
  final bool localDevelopment;
  final String klipyApiKey;
  static const scheme = 'com.sadafm.mobile';

  bool get configured {
    bool isOrigin(String value) {
      final uri = Uri.tryParse(value);
      return uri != null &&
          isSupportedServiceOrigin(
            uri,
            allowLocalDevelopmentHttp:
                localDevelopment && Platform.isAndroid && kDebugMode,
          );
    }

    return RegExp(r'^[a-zA-Z0-9.-]+$').hasMatch(domain) &&
        clientId.trim().isNotEmpty &&
        !clientId.startsWith('YOUR_') &&
        audience.isNotEmpty &&
        isOrigin(userOrigin) &&
        isOrigin(roomOrigin);
  }
}

class NativeAuth {
  NativeAuth(this.config)
    : _auth = Auth0(config.domain, config.clientId, useDPoP: true);
  final MobileConfiguration config;
  final Auth0 _auth;

  String? _displayName;

  /// Name from the Auth0 profile (requires the `profile` scope), used only
  /// to prefill onboarding. Null when Auth0 has no usable name — database
  /// connections often report the email address as the name, and that must
  /// never become a public display name by default.
  String? get displayName => _displayName;

  void _rememberName(Credentials credentials) {
    final user = credentials.user;
    final givenFamily = [user.givenName, user.familyName]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join(' ');
    for (final candidate in [user.name, givenFamily, user.nickname]) {
      final name = candidate?.trim() ?? '';
      if (name.isNotEmpty && !name.contains('@')) {
        _displayName = name;
        return;
      }
    }
    _displayName = null;
  }

  static const _dpopChannel = MethodChannel('auth0.com/auth0_flutter/dpop');

  Map<String, dynamic> _androidDpopMetadata() => {
    '_account': {'domain': config.domain, 'clientId': config.clientId},
    '_userAgent': {'name': 'auth0-flutter', 'version': '3.2.0'},
  };

  Future<void> _clearDpopKey() async {
    // Work around auth0_flutter 3.2.0 on Android: Auth0FlutterDPoPMethodCallHandler
    // validates _account and _userAgent, which MethodChannelAuth0FlutterDPoP omits.
    if (Platform.isAndroid) {
      await _dpopChannel.invokeMapMethod(
        'dpop#clearDPoPKey',
        _androidDpopMetadata(),
      );
      return;
    }
    await _auth.clearDPoPKey();
  }

  Future<Map<String, String>> _dpopHeaders({
    required String url,
    required String method,
    required String accessToken,
    required String tokenType,
  }) async {
    if (Platform.isAndroid) {
      final result = await _dpopChannel.invokeMapMethod<Object?, Object?>(
        'dpop#getDPoPHeaders',
        {
          ..._androidDpopMetadata(),
          'url': url,
          'method': method,
          'accessToken': accessToken,
          'tokenType': tokenType,
        },
      );
      if (result == null) {
        throw StateError('Auth0 DPoP channel returned null');
      }
      return result.map((key, value) => MapEntry('$key', '$value'));
    }
    return _auth.getDPoPHeaders(
      url: url,
      method: method,
      accessToken: accessToken,
      tokenType: tokenType,
    );
  }

  Future<String?> restore() async {
    if (!await _auth.credentialsManager.hasValidCredentials()) return null;
    final credentials = await _auth.credentialsManager.credentials();
    if (!_isDpopToken(credentials)) {
      await _auth.credentialsManager.clearCredentials();
      await _clearDpopKey();
      return null;
    }
    _rememberName(credentials);
    return credentials.user.sub;
  }

  Future<String> signIn({bool createAccount = false, String? uiLocale}) async {
    final locale = uiLocale?.trim().toLowerCase();
    final credentials = await _auth
        .webAuthentication(scheme: MobileConfiguration.scheme)
        .login(
          audience: config.audience,
          // `profile` matches the web app and supplies the name used to
          // prefill onboarding; no email scope is requested.
          scopes: {'openid', 'profile', 'offline_access'},
          parameters: {
            if (createAccount) ...{'screen_hint': 'signup', 'prompt': 'login'},
            if (locale != null && locale.isNotEmpty) 'ui_locales': locale,
          },
        );
    if (!_isDpopToken(credentials)) {
      await _auth.credentialsManager.clearCredentials();
      await _clearDpopKey();
      throw StateError('Auth0 did not issue a DPoP-bound access token');
    }
    _rememberName(credentials);
    return credentials.user.sub;
  }

  Future<String> token(String subject) async {
    final credentials = await _auth.credentialsManager.credentials();
    if (credentials.user.sub != subject) throw StateError('Account changed');
    if (!_isDpopToken(credentials)) {
      throw StateError('A DPoP-bound account session is required');
    }
    return credentials.accessToken;
  }

  Future<Map<String, String>> requestHeaders(
    String subject,
    Uri uri,
    String method,
  ) async {
    final credentials = await _auth.credentialsManager.credentials();
    if (credentials.user.sub != subject) throw StateError('Account changed');
    if (!_isDpopToken(credentials)) {
      throw StateError('A DPoP-bound account session is required');
    }
    return _dpopHeaders(
      url: uri.toString(),
      method: method.toUpperCase(),
      accessToken: credentials.accessToken,
      tokenType: credentials.tokenType,
    );
  }

  /// Forced credential renewal via the refresh-token grant, for the one
  /// bounded retry after a 401. Unlike [token]/[requestHeaders], which
  /// reuse stored credentials until near expiry, this always asks Auth0 for
  /// fresh credentials, so a revoked or server-rejected access token is
  /// replaced instead of replayed.
  Future<void> renew(String subject) async {
    final credentials = await _auth.credentialsManager.renewCredentials();
    if (credentials.user.sub != subject) throw StateError('Account changed');
    if (!_isDpopToken(credentials)) {
      throw StateError('A DPoP-bound account session is required');
    }
  }

  /// Drops the local session without the browser logout round-trip, for a
  /// session the service has already rejected (terminal 401). The account
  /// gate then shows the signed-out page; the next sign-in is a fresh login.
  Future<void> clearLocalSession() async {
    _displayName = null;
    try {
      await _auth.credentialsManager.clearCredentials();
    } finally {
      await _clearDpopKey();
    }
  }

  Future<void> signOut() async {
    _displayName = null;
    try {
      await _auth
          .webAuthentication(scheme: MobileConfiguration.scheme)
          .logout();
    } finally {
      await _auth.credentialsManager.clearCredentials();
      await _clearDpopKey();
    }
  }

  bool _isDpopToken(Credentials credentials) =>
      credentials.tokenType.toLowerCase() == 'dpop';
}
