#!/usr/bin/env bash
# Inspect the actual APK after Gradle completes. This is not a release-signing check.
set -euo pipefail

apk=${1:-build/app/outputs/flutter-apk/app-debug.apk}
application_id=${2:-com.sadafm.mobile}
sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
build_tools=36.0.0

fail() { printf 'APK check failed: %s\n' "$*" >&2; exit 1; }

[[ -n "$sdk" ]] || fail 'Set ANDROID_HOME or ANDROID_SDK_ROOT.'
tools="$sdk/build-tools/$build_tools"
analyzer="$sdk/cmdline-tools/latest/bin/apkanalyzer"
[[ -x "$tools/aapt" && -x "$tools/apksigner" ]] ||
  fail "Install Android build-tools $build_tools."
[[ -x "$analyzer" ]] || fail 'Install Android command-line tools (latest).'
[[ -s "$apk" ]] || fail "No APK found at $apk."

badging=$("$tools/aapt" dump badging "$apk")
case "$badging" in
  "package: name='$application_id' "*) ;;
  *) fail "The APK application ID is not $application_id." ;;
esac
grep -qx 'application-debuggable' <<< "$badging" ||
  fail 'The APK is not a debug build.'
grep -q "^native-code:.*'arm64-v8a'" <<< "$badging" ||
  fail 'The APK does not contain ARM64 native code.'
# A raw Gradle build can omit Flutter plugin discovery entirely and still
# produce a signed, ARM64 APK. Check the actual defined DEX classes before
# publishing an artifact; a debug APK must include these critical plugins.
dex_classes=$("$analyzer" dex packages --defined-only "$apk")
for class in \
  io.flutter.plugins.GeneratedPluginRegistrant \
  com.sadafm.mobile.RoomPlaybackService \
  com.auth0.auth0_flutter.Auth0FlutterPlugin \
  io.livekit.plugin.LiveKitPlugin \
  com.cloudwebrtc.webrtc.FlutterWebRTCPlugin \
  io.flutter.plugins.firebase.messaging.FlutterFirebaseMessagingPlugin; do
  awk -v class="$class" '$1 == "C" && $2 == "d" && $NF == class { found=1 } END { exit !found }' \
    <<< "$dex_classes" || fail "Required runtime class missing: $class. Run flutter pub get before building."
done
# ABI metadata alone can come from an unrelated plugin library. Confirm the
# ARM64 Flutter engine, WebRTC transport, and debug Dart kernel are packaged.
files=$("$analyzer" files list "$apk")
for entry in \
  /lib/arm64-v8a/libflutter.so \
  /lib/arm64-v8a/libjingle_peerconnection_so.so \
  /assets/flutter_assets/kernel_blob.bin; do
  grep -Fxq "$entry" <<< "$files" || fail "Required runtime file missing: $entry"
done
"$tools/apksigner" verify --verbose "$apk"
grep -E '^(package:|sdkVersion:|targetSdkVersion:|native-code:)' <<< "$badging"
