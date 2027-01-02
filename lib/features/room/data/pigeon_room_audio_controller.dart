import 'dart:async';
import 'livekit_room_engine.dart';
import 'room_audio_service.g.dart';

/// Bridges Pigeon-generated `RoomAudioHostApi` into `NativeRoomAudioController`.
final class PigeonRoomAudioController implements NativeRoomAudioController {
  PigeonRoomAudioController({RoomAudioHostApi? hostApi})
      : _hostApi = hostApi ?? RoomAudioHostApi();

  final RoomAudioHostApi _hostApi;

  @override
  Future<void> startRoomAudio({
    required String roomId,
    required String roomTitle,
    required bool isOnStage,
    required bool isMuted,
  }) {
    return _hostApi.startRoomAudio(
      roomId: roomId,
      roomTitle: roomTitle,
      isOnStage: isOnStage,
      isMuted: isMuted,
    );
  }

  @override
  Future<void> updateRoomAudio({
    required String roomTitle,
    required bool isOnStage,
    required bool isMuted,
  }) {
    return _hostApi.updateRoomAudio(
      roomTitle: roomTitle,
      isOnStage: isOnStage,
      isMuted: isMuted,
    );
  }

  @override
  Future<void> stopRoomAudio() => _hostApi.stopRoomAudio();

  @override
  Future<void> setSpeakerphone({required bool enabled}) =>
      _hostApi.setSpeakerphone(enabled: enabled);
}

/// Receives iOS CallKit / Android Foreground Service callbacks back into Dart.
/// Call `PigeonRoomAudioCallbacks.bind(...)` once in `SadaFmApp` initialization.
final class PigeonRoomAudioCallbacks implements RoomAudioFlutterApi {
  PigeonRoomAudioCallbacks({
    required Future<void> Function(bool isMuted) onMuteToggled,
    required Future<void> Function() onLeaveRequested,
    required Future<void> Function(bool interrupted) onInterruptionChanged,
  })  : _onMuteToggled = onMuteToggled,
        _onLeaveRequested = onLeaveRequested,
        _onInterruptionChanged = onInterruptionChanged;

  final Future<void> Function(bool isMuted) _onMuteToggled;
  final Future<void> Function() _onLeaveRequested;
  final Future<void> Function(bool interrupted) _onInterruptionChanged;

  static void bind({
    required Future<void> Function(bool isMuted) onMuteToggled,
    required Future<void> Function() onLeaveRequested,
    required Future<void> Function(bool interrupted) onInterruptionChanged,
  }) {
    RoomAudioFlutterApi.setUp(
      PigeonRoomAudioCallbacks(
        onMuteToggled: onMuteToggled,
        onLeaveRequested: onLeaveRequested,
        onInterruptionChanged: onInterruptionChanged,
      ),
    );
  }

  @override
  void onOsMuteToggled(bool isMuted) => unawaited(_onMuteToggled(isMuted));

  @override
  void onOsLeaveRequested() => unawaited(_onLeaveRequested());

  @override
  void onAudioInterruptionChanged(bool interrupted) =>
      unawaited(_onInterruptionChanged(interrupted));
}
