import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/features/room/data/room_audio_service.g.dart',
    kotlinOut:
        'android/app/src/main/kotlin/com/sadafm/mobile/RoomAudioService.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.sadafm.mobile'),
    swiftOut: 'ios/Runner/RoomAudioService.g.swift',
  ),
)
/// Dart -> Native OS audio service control (iOS CallKit / Android Foreground Service).
@HostApi()
abstract class RoomAudioHostApi {
  @asyncCallback
  void startRoomAudio({
    required String roomId,
    required String roomTitle,
    required bool isOnStage,
    required bool isMuted,
  });

  @asyncCallback
  void updateRoomAudio({
    required String roomTitle,
    required bool isOnStage,
    required bool isMuted,
  });

  @asyncCallback
  void stopRoomAudio();

  @asyncCallback
  void setSpeakerphone({required bool enabled});
}

/// Native OS -> Dart callbacks (lock-screen mute/end, phone call interruptions).
@FlutterApi()
abstract class RoomAudioFlutterApi {
  void onOsMuteToggled(bool isMuted);
  void onOsLeaveRequested();
  void onAudioInterruptionChanged(bool interrupted);
}
