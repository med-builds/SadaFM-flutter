import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AudioOwner { none, liveRoom, dmVoiceNotePlayback, dmVoiceNoteRecording }

/// Single audio arbiter so LiveKit voice rooms and DM voice notes never collide.
final class AudioFocusCoordinator extends Notifier<AudioOwner> {
  void Function()? _pauseDmPlayback;
  void Function()? _cancelDmRecording;
  void Function()? _muteLiveRoomMic;

  @override
  AudioOwner build() => AudioOwner.none;

  void registerHandlers({
    void Function()? pauseDmPlayback,
    void Function()? cancelDmRecording,
    void Function()? muteLiveRoomMic,
  }) {
    if (pauseDmPlayback != null) _pauseDmPlayback = pauseDmPlayback;
    if (cancelDmRecording != null) _cancelDmRecording = cancelDmRecording;
    if (muteLiveRoomMic != null) _muteLiveRoomMic = muteLiveRoomMic;
  }

  /// Called before joining or unmuting in a live voice room.
  void claimForLiveRoom() {
    if (state == AudioOwner.dmVoiceNotePlayback) {
      _pauseDmPlayback?.call();
    } else if (state == AudioOwner.dmVoiceNoteRecording) {
      _cancelDmRecording?.call();
    }
    state = AudioOwner.liveRoom;
  }

  /// Called before playing or recording a DM voice note.
  /// Mutes the live room microphone automatically if the user is on stage.
  void claimForDmVoiceNote({required bool recording}) {
    if (state == AudioOwner.liveRoom) {
      _muteLiveRoomMic?.call();
    } else if (recording && state == AudioOwner.dmVoiceNotePlayback) {
      _pauseDmPlayback?.call();
    }
    state = recording
        ? AudioOwner.dmVoiceNoteRecording
        : AudioOwner.dmVoiceNotePlayback;
  }

  void release(AudioOwner owner) {
    if (state == owner) {
      state = AudioOwner.none;
    }
  }
}

final audioFocusCoordinatorProvider =
    NotifierProvider<AudioFocusCoordinator, AudioOwner>(
  AudioFocusCoordinator.new,
);
