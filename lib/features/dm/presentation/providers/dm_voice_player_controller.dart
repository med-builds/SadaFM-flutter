import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import '../../../../core/audio/audio_focus_coordinator.dart';
import '../../../../core/http/api_error.dart';
import '../../data/dm_api.dart';

/// Shared state for inline DM voice-note and local draft playback.
final class DmVoicePlayerState {
  const DmVoicePlayerState({
    this.activeKey,
    this.loading = false,
    this.playing = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.error,
  });

  /// Either a `DmMessage.id` or `'draft:<filePath>'`.
  final String? activeKey;
  final bool loading;
  final bool playing;
  final Duration position;
  final Duration duration;
  final double speed;
  final String? error;

  double get progress {
    final total = duration.inMilliseconds;
    if (total <= 0) return 0;
    return (position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  DmVoicePlayerState copyWith({
    String? activeKey,
    bool clearActiveKey = false,
    bool? loading,
    bool? playing,
    Duration? position,
    Duration? duration,
    double? speed,
    String? error,
    bool clearError = false,
  }) {
    return DmVoicePlayerState(
      activeKey: clearActiveKey ? null : (activeKey ?? this.activeKey),
      loading: loading ?? this.loading,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Single-instance DM voice-note player coordinated with `AudioFocusCoordinator`.
///
/// Mirrors `DM_LIMITS.signedUrlCacheMaxEntries = 40` by keeping an LRU cache of
/// up to 40 downloaded voice-note temp files.
final class DmVoicePlayerController extends Notifier<DmVoicePlayerState> {
  static const _maxCacheEntries = 40;

  late final AudioPlayer _player;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  final Map<String, String> _cachedPaths = {};

  @override
  DmVoicePlayerState build() {
    _player = AudioPlayer();

    ref.read(audioFocusCoordinatorProvider.notifier).registerHandlers(
          pauseDmPlayback: () => unawaited(pause()),
        );

    _posSub = _player.positionStream.listen((pos) {
      if (ref.mounted && state.activeKey != null) {
        state = state.copyWith(position: pos);
      }
    });

    _durSub = _player.durationStream.listen((dur) {
      if (ref.mounted && dur != null && state.activeKey != null) {
        state = state.copyWith(duration: dur);
      }
    });

    _stateSub = _player.playerStateStream.listen((playerState) {
      if (!ref.mounted) return;
      if (playerState.processingState == ProcessingState.completed) {
        unawaited(_player.seek(Duration.zero));
        unawaited(_player.pause());
        ref
            .read(audioFocusCoordinatorProvider.notifier)
            .release(AudioOwner.dmVoiceNotePlayback);
        state = state.copyWith(
          playing: false,
          position: Duration.zero,
        );
      } else {
        state = state.copyWith(playing: playerState.playing);
      }
    });

    ref.onDispose(() {
      unawaited(_posSub?.cancel());
      unawaited(_durSub?.cancel());
      unawaited(_stateSub?.cancel());
      unawaited(_player.dispose());
    });

    return const DmVoicePlayerState();
  }

  Future<void> toggleMessage(String messageId, {int? fallbackDurationMs}) async {
    if (state.activeKey == messageId && !state.loading) {
      if (state.playing) {
        await pause();
      } else {
        ref
            .read(audioFocusCoordinatorProvider.notifier)
            .claimForDmVoiceNote(recording: false);
        await _player.play();
      }
      return;
    }

    ref
        .read(audioFocusCoordinatorProvider.notifier)
        .claimForDmVoiceNote(recording: false);

    state = DmVoicePlayerState(
      activeKey: messageId,
      loading: true,
      duration: Duration(milliseconds: fallbackDurationMs ?? 0),
      speed: state.speed,
    );

    try {
      final path = await _resolveMessageFile(messageId);
      if (!ref.mounted || state.activeKey != messageId) return;
      await _player.setFilePath(path);
      await _player.setSpeed(state.speed);
      if (!ref.mounted || state.activeKey != messageId) return;
      state = state.copyWith(loading: false, clearError: true);
      await _player.play();
    } catch (error) {
      if (!ref.mounted || state.activeKey != messageId) return;
      final failure = describeHttpFailure(error, "Couldn't play voice note.");
      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .release(AudioOwner.dmVoiceNotePlayback);
      state = state.copyWith(
        loading: false,
        playing: false,
        error: failure.message,
      );
    }
  }

  Future<void> toggleLocalDraft(String filePath, {int? durationMs}) async {
    final key = 'draft:$filePath';
    if (state.activeKey == key && !state.loading) {
      if (state.playing) {
        await pause();
      } else {
        ref
            .read(audioFocusCoordinatorProvider.notifier)
            .claimForDmVoiceNote(recording: false);
        await _player.play();
      }
      return;
    }

    ref
        .read(audioFocusCoordinatorProvider.notifier)
        .claimForDmVoiceNote(recording: false);

    state = DmVoicePlayerState(
      activeKey: key,
      loading: true,
      duration: Duration(milliseconds: durationMs ?? 0),
      speed: state.speed,
    );

    try {
      await _player.setFilePath(filePath);
      await _player.setSpeed(state.speed);
      if (!ref.mounted || state.activeKey != key) return;
      state = state.copyWith(loading: false, clearError: true);
      await _player.play();
    } catch (_) {
      if (!ref.mounted || state.activeKey != key) return;
      state = state.copyWith(
        loading: false,
        playing: false,
        error: "Couldn't preview recording.",
      );
    }
  }

  Future<void> seekRatio(double ratio) async {
    final totalMs = state.duration.inMilliseconds;
    if (totalMs <= 0) return;
    final target = Duration(
      milliseconds: (totalMs * ratio.clamp(0.0, 1.0)).round(),
    );
    await _player.seek(target);
  }

  Future<void> cycleSpeed() async {
    final next = switch (state.speed) {
      < 1.25 => 1.5,
      < 1.75 => 2.0,
      _ => 1.0,
    };
    await _player.setSpeed(next);
    if (ref.mounted) state = state.copyWith(speed: next);
  }

  Future<void> pause() async {
    if (_player.playing) {
      await _player.pause();
    }
    ref
        .read(audioFocusCoordinatorProvider.notifier)
        .release(AudioOwner.dmVoiceNotePlayback);
    if (ref.mounted) state = state.copyWith(playing: false);
  }

  Future<void> stop() async {
    await _player.stop();
    ref
        .read(audioFocusCoordinatorProvider.notifier)
        .release(AudioOwner.dmVoiceNotePlayback);
    if (ref.mounted) {
      state = DmVoicePlayerState(speed: state.speed);
    }
  }

  Future<String> _resolveMessageFile(String messageId) async {
    final existing = _cachedPaths[messageId];
    if (existing != null && await File(existing).exists()) {
      return existing;
    }

    final bytes = await ref.read(dmApiProvider).downloadVoiceBytes(messageId);
    final dir = await getTemporaryDirectory();
    final safeName = messageId.replaceAll(RegExp('[^a-zA-Z0-9_-]'), '_');
    final file = File('${dir.path}/sada_vn_$safeName.m4a');
    await file.writeAsBytes(bytes, flush: true);

    if (_cachedPaths.length >= _maxCacheEntries) {
      final oldestKey = _cachedPaths.keys.first;
      final oldestPath = _cachedPaths.remove(oldestKey);
      if (oldestPath != null) {
        try {
          await File(oldestPath).delete();
        } catch (e) {
          debugPrint('Voice cache eviction failed: $e');
        }
      }
    }
    _cachedPaths[messageId] = file.path;
    return file.path;
  }
}

final dmVoicePlayerProvider =
    NotifierProvider<DmVoicePlayerController, DmVoicePlayerState>(
  DmVoicePlayerController.new,
);
