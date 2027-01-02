import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Auth0 constants matching `src/app/core/auth/auth.constants.ts`.
abstract final class SadaAuthConstants {
  static const userIdClaim = 'https://sadafm.app/user_id';
  static const apiScopes = 'openid profile email offline_access';
  static const auth0Scheme = 'com.sadafm.mobile';
}

/// Compile-time environment configuration loaded via `--dart-define-from-file=env/prod.json`.
final class AppConfig {
  const AppConfig({
    required this.auth0Domain,
    required this.auth0ClientId,
    required this.auth0Audience,
    required this.userApiOrigin,
    required this.liveApiOrigin,
    required this.firebaseProjectId,
    required this.firebaseMessagingSenderId,
    required this.firebaseAndroidAppId,
    required this.firebaseAndroidApiKey,
    required this.firebaseIosAppId,
    required this.firebaseIosApiKey,
    required this.messagingEnabled,
  });

  factory AppConfig.fromEnvironment() => const AppConfig(
    auth0Domain: String.fromEnvironment(
      'AUTH0_DOMAIN',
      defaultValue: 'dev-fffl5f080xabhazz.us.auth0.com',
    ),
    auth0ClientId: String.fromEnvironment(
      'AUTH0_NATIVE_CLIENT_ID',
      defaultValue: '6vq0D7RMKmPHl5SqRR8r2yhK89YZ0ZLc',
    ),
    auth0Audience: String.fromEnvironment(
      'AUTH0_AUDIENCE',
      defaultValue: 'https://api.jtalk.app',
    ),
    userApiOrigin: String.fromEnvironment(
      'USER_API_ORIGIN',
      defaultValue: 'https://sadafm.com',
    ),
    liveApiOrigin: String.fromEnvironment(
      'LIVE_API_ORIGIN',
      defaultValue: 'https://sadafm.com',
    ),
    firebaseProjectId: String.fromEnvironment(
      'FIREBASE_PROJECT_ID',
      defaultValue: 'sadafm-push',
    ),
    firebaseMessagingSenderId: String.fromEnvironment(
      'FIREBASE_MESSAGING_SENDER_ID',
      defaultValue: '512182400031',
    ),
    firebaseAndroidAppId: String.fromEnvironment(
      'FIREBASE_ANDROID_APP_ID',
      defaultValue: '1:512182400031:android:2c3a6f55ffebfc0cee112a',
    ),
    firebaseAndroidApiKey: String.fromEnvironment(
      'FIREBASE_ANDROID_API_KEY',
      defaultValue: 'AIzaSyAc6tKrOlx2yVPL2P22deb2BR6-E7WftFo',
    ),
    firebaseIosAppId: String.fromEnvironment(
      'FIREBASE_IOS_APP_ID',
      defaultValue: '1:512182400031:ios:e613b321acfc0194ee112a',
    ),
    firebaseIosApiKey: String.fromEnvironment(
      'FIREBASE_IOS_API_KEY',
      defaultValue: 'AIzaSyCaLwjttuz6BR3Xyt_pxry6EWu2benqjyw',
    ),
    messagingEnabled: bool.fromEnvironment(
      'MESSAGING_ENABLED',
      defaultValue: true,
    ),
  );

  final String auth0Domain;
  final String auth0ClientId;
  final String auth0Audience;
  final String userApiOrigin;
  final String liveApiOrigin;
  final String firebaseProjectId;
  final String firebaseMessagingSenderId;
  final String firebaseAndroidAppId;
  final String firebaseAndroidApiKey;
  final String firebaseIosAppId;
  final String firebaseIosApiKey;
  final bool messagingEnabled;

  String get apiBaseUrl => '${_trimTrailingSlash(userApiOrigin)}/api';
  String get liveApiBaseUrl => '${_trimTrailingSlash(liveApiOrigin)}/api';

  /// Routes `/v1/users`, `/v1/dm`, `/v1/conversations`, `/v1/message-requests`,
  /// and public `/v1/notifications` to `USER_API_ORIGIN`, and voice-room paths
  /// to `LIVE_API_ORIGIN` (mirrors `resolveDpopRequestUrl` in `dpop-headers.ts`).
  Uri resolveApiUri(String path) {
    final normalizedPath = path.startsWith('/api/')
        ? path
        : '/api${path.startsWith('/') ? path : '/$path'}';
    final isInternalNotification = RegExp(
      r'^/api/v1/notifications/internal(?:/|$)',
    ).hasMatch(normalizedPath);
    final isUserService =
        RegExp(r'^/api/v1/(?:conversations|message-requests|dm|users)(?:/|$)')
            .hasMatch(normalizedPath) ||
        (RegExp(r'^/api/v1/notifications(?:/|$)').hasMatch(normalizedPath) &&
            !isInternalNotification);

    final origin = _trimTrailingSlash(
      isUserService ? userApiOrigin : liveApiOrigin,
    );
    return Uri.parse('$origin$normalizedPath');
  }

  /// Credentials may only go to HTTPS API endpoints on configured SadaFM origins.
  bool isTrustedApiUri(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/api/'))
      return false;
    return [userApiOrigin, liveApiOrigin]
        .map(Uri.parse)
        .any(
          (origin) =>
              origin.scheme == 'https' &&
              origin.host == uri.host &&
              origin.port == uri.port,
        );
  }

  static String _trimTrailingSlash(String value) =>
      value.endsWith('/') ? value.substring(0, value.length - 1) : value;
}

final appConfigProvider = Provider<AppConfig>((ref) {
  return AppConfig.fromEnvironment();
});
