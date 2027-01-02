# SadaFM Mobile — Unified Pre-Configured Bootstrap

All four vertical-spine modules merged into a single drop-in Flutter project configured with your Auth0 tenant (`dev-fffl5f080xabhazz.us.auth0.com`), API origins (`https://sadafm.com`), and Firebase project (`sadafm-push`).

## 1. Auth0 Dashboard Checklist (Native App `6vq0D7RMKmPHl5SqRR8r2yhK89YZ0ZLc`)

Add these exact URLs to **Allowed Callback URLs** and **Allowed Logout URLs** in Auth0:

- Android: `com.sadafm.mobile://dev-fffl5f080xabhazz.us.auth0.com/android/com.sadafm.mobile/callback`
- iOS: `com.sadafm.mobile://dev-fffl5f080xabhazz.us.auth0.com/ios/com.sadafm.mobile/callback`

Also verify **Sender Constraining (DPoP)** and **Refresh Token Rotation** are enabled on the native application, and `https://api.jtalk.app` is authorized.

## 2. Generate Pigeon Bindings & Run

```bash
flutter pub get
dart run pigeon --input pigeons/dpop_signer.dart
dart run pigeon --input pigeons/room_audio_service.dart
flutter run --dart-define-from-file=env/prod.json
```

## 3. Native Platform Snippets to Merge

- **Android:**
  - `android/app/build.gradle.snippet.kts` -> `defaultConfig` (`applicationId` + `manifestPlaceholders`)
  - `android/app/src/main/AndroidManifest.snippet.xml` -> permissions + `VoiceRoomForegroundService`
  - `android/app/src/main/kotlin/com/sadafm/mobile/MainActivity.snippet.kt` -> register `DpopSignerHostApi` and `RoomAudioHostApi`
- **iOS:**
  - `ios/Runner/Info.plist.snippet.xml` + `ios/Runner/Info.plist.auth0.snippet.xml` -> `Info.plist`
  - Add `DpopSignerImpl.swift` and `RoomAudioServiceImpl.swift` to the Xcode `Runner` target and register both in `AppDelegate.swift`.
  - Ensure your Xcode Bundle Identifier is `com.sadafm.mobile` (or update `SadaAuthConstants.auth0Scheme` and `iosBundleId` to match your actual bundle ID).

## Engagement Packs (Shared JSON) & Static Analysis

Export localized (`en`/`fr`/`ar`) quiz and game packs directly from `SadaFM-frontend` without duplicating TypeScript into Dart:

```bash
node --experimental-strip-types scripts/export-engagement-packs.mjs ../SadaFM-frontend
```

Verify strict Dart 3 lints locally (`analysis_options.yaml`):

```bash
flutter pub get
dart run pigeon --input pigeons/dpop_signer.dart
dart run pigeon --input pigeons/room_audio_controller.dart
flutter analyze
```
