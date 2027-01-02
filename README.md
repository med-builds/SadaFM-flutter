# SadaFM Mobile — Unified Pre-Configured Bootstrap

All four vertical-spine modules merged into a single drop-in Flutter project configured with your Auth0 tenant (`dev-fffl5f080xabhazz.us.auth0.com`), API origins (`https://sadafm.com`), and Firebase project (`sadafm-push`).

## 1. Auth0 Dashboard Checklist (Native App `6vq0D7RMKmPHl5SqRR8r2yhK89YZ0ZLc`)

Add these exact URLs to **Allowed Callback URLs** and **Allowed Logout URLs** in Auth0:

- Android: `com.sadafm.mobile://dev-fffl5f080xabhazz.us.auth0.com/android/com.sadafm.mobile/callback`
- iOS: `com.sadafm.mobile://dev-fffl5f080xabhazz.us.auth0.com/ios/com.sadafm.mobile/callback`

Also verify **Sender Constraining (DPoP)** and **Refresh Token Rotation** are enabled on the native application, and `https://api.jtalk.app` is authorized.

The official Auth0 Flutter SDK owns PKCE, native credential storage, refresh-token renewal, and DPoP key management. No separate DPoP signer or client secret is needed. The API requires the `https://sadafm.app/user_id` UUID claim and a DPoP-bound token. The scoped Android SDK 3.2.0 metadata workaround matches the already-tested backend branch.

## 2. Generate Pigeon Bindings & Run

This branch is the supplied Flutter bootstrap, not yet a complete Android/iOS runner. Generate the missing platform scaffold in a temporary project with `flutter create --platforms=android,ios --org=com.sadafm --project-name=mobile <temporary-directory>`. Preserve this repository’s supplied Dart code, pubspec, native source files, and configuration when merging the runner. Do not copy a generated main.dart or pubspec over the app. Merge the native configuration below before attempting a device build.

```bash
flutter pub get
dart run pigeon --input pigeons/room_audio_service.dart
flutter run --dart-define-from-file=env/prod.json
```

## 3. Native Platform Snippets to Merge

- **Android:**
  - `android/app/build.gradle.snippet.kts` -> `defaultConfig` (`applicationId` + `manifestPlaceholders`)
  - `android/app/src/main/AndroidManifest.snippet.xml` -> permissions + `VoiceRoomForegroundService`
  - `android/app/src/main/kotlin/com/sadafm/mobile/MainActivity.snippet.kt` -> register `RoomAudioHostApi`
- **iOS:**
  - `ios/Runner/Info.plist.snippet.xml` + `ios/Runner/Info.plist.auth0.snippet.xml` -> `Info.plist`
  - Add `IosRoomAudioController.swift` to the Xcode `Runner` target and register it in `AppDelegate.swift`.
  - Ensure your Xcode Bundle Identifier is `com.sadafm.mobile` (or update `SadaAuthConstants.auth0Scheme`  to match your actual bundle ID).

## Engagement Packs (Shared JSON) & Static Analysis

Export localized (`en`/`fr`/`ar`) quiz and game packs directly from `SadaFM-frontend` without duplicating TypeScript into Dart:

```bash
node --experimental-strip-types scripts/export-engagement-packs.mjs ../SadaFM-frontend
```

Verify strict Dart 3 lints locally (`analysis_options.yaml`):

```bash
flutter pub get
dart run pigeon --input pigeons/room_audio_service.dart
flutter analyze
```
