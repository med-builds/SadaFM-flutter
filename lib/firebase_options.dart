import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'core/config/app_config.dart';

/// Builds platform-specific `FirebaseOptions` from `AppConfig` (`--dart-define-from-file`).
abstract final class SadaFirebaseOptions {
  static FirebaseOptions fromConfig(AppConfig config) {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => FirebaseOptions(
          apiKey: config.firebaseAndroidApiKey,
          appId: config.firebaseAndroidAppId,
          messagingSenderId: config.firebaseMessagingSenderId,
          projectId: config.firebaseProjectId,
        ),
      TargetPlatform.iOS => FirebaseOptions(
          apiKey: config.firebaseIosApiKey,
          appId: config.firebaseIosAppId,
          messagingSenderId: config.firebaseMessagingSenderId,
          projectId: config.firebaseProjectId,
          iosBundleId: SadaAuthConstants.auth0Scheme,
        ),
      _ => throw UnsupportedError(
          'SadaFirebaseOptions is configured for Android and iOS only.',
        ),
    };
  }
}
