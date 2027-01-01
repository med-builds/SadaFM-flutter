#!/usr/bin/env bash
# Inspect the actual APK after Gradle completes. This is not a release-signing check.
set -euo pipefail

apk=${1:-build/app/outputs/flutter-apk/app-debug.apk}
application_id=${2:-com.sadafm.mobile}
auth0_domain=${3:-dev-fffl5f080xabhazz.us.auth0.com}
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
# Verify the final package exposes only the intended Auth0 redirect.
manifest=$("$analyzer" manifest print "$apk")
python3 -c '
import sys
import xml.etree.ElementTree as ET

application_id, domain = sys.argv[1:]
android = "{http://schemas.android.com/apk/res/android}"
root = ET.parse(sys.stdin).getroot()
app = root.find("application")
activities = [
    activity for activity in app.findall("activity")
    if activity.get(android + "name") == "com.auth0.android.provider.RedirectActivity"
]
if len(activities) != 1 or activities[0].get(android + "exported") != "true":
    sys.exit("Expected exactly one exported Auth0 RedirectActivity.")
activity = activities[0]
filters = activity.findall("intent-filter")
if len(filters) != 1:
    sys.exit("Expected exactly one Auth0 redirect filter.")
intent = filters[0]
actions = {node.get(android + "name") for node in intent.findall("action")}
categories = {node.get(android + "name") for node in intent.findall("category")}
if actions != {"android.intent.action.VIEW"} or categories != {
    "android.intent.category.DEFAULT", "android.intent.category.BROWSABLE"
}:
    sys.exit("Auth0 redirect cannot be opened by the browser.")
data = intent.findall("data")
if len(data) != 1 or any(data[0].get(android + key) != value for key, value in {
    "scheme": application_id,
    "host": domain,
    "pathPrefix": f"/android/{application_id}/callback",
}.items()):
    sys.exit("Unexpected Auth0 callback filter in the APK.")
' "$application_id" "$auth0_domain" <<< "$manifest"
"$tools/apksigner" verify --verbose "$apk"
grep -E '^(package:|sdkVersion:|targetSdkVersion:|native-code:)' <<< "$badging"
