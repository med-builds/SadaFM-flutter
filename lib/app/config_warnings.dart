import 'package:flutter/foundation.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';

/// Release-config validation that never crashes the app: a build missing
/// public configuration degrades feature by feature (sign-in gate explains
/// itself, push shows unavailable, GIF search hides), so the job here is one
/// clear log line naming what is missing instead of silent dead features.
List<String> missingConfigWarnings(
  MobileConfiguration config, {
  required bool pushConfigured,
}) => [
  if (!config.configured)
    'Auth0/service origins are not configured '
        '(AUTH0_DOMAIN, AUTH0_NATIVE_CLIENT_ID, AUTH0_AUDIENCE, '
        'USER_API_ORIGIN, LIVE_API_ORIGIN); sign-in is unavailable',
  if (!pushConfigured)
    'Firebase push is not configured '
        '(FIREBASE_PROJECT_ID, FIREBASE_MESSAGING_SENDER_ID, '
        'FIREBASE_ANDROID_APP_ID/FIREBASE_IOS_APP_ID and matching API keys); '
        'device notifications are unavailable',
  if (config.klipyApiKey.trim().isEmpty ||
      config.klipyApiKey.startsWith('YOUR_'))
    'KLIPY_API_KEY is not configured; GIF search is unavailable',
];

bool _logged = false;

/// Logs [missingConfigWarnings] once per process. Visible in release logs
/// (debugPrint is not stripped) without showing members a config error they
/// cannot act on.
void logMissingConfigOnce(
  MobileConfiguration config, {
  required bool pushConfigured,
}) {
  if (_logged) return;
  _logged = true;
  for (final warning in missingConfigWarnings(
    config,
    pushConfigured: pushConfigured,
  )) {
    debugPrint('[SadaFM config] WARNING: $warning');
  }
}
