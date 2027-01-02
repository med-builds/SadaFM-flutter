import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sadafm_mobile/core/platform/room_audio_gate.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';

final dmAudioSupportedProvider = Provider(
  (_) => Platform.isAndroid || Platform.isIOS,
);

final dmAudioProvider = Provider.autoDispose((ref) {
  ref.watch(sessionProvider.select((state) => state.asData?.value));
  final room = ref.watch(liveVoiceProvider);
  final gate = ref.watch(roomAudioGateProvider);
  final controller = DmAudioController(
    permitted: () =>
        ref.read(dmAudioSupportedProvider) &&
        !gate.reserved &&
        room.roomId == null &&
        !room.busy,
  );
  var wasAllowed = controller.available;
  void roomChanged() {
    final allowed = controller.available;
    if (allowed == wasAllowed) return;
    wasAllowed = allowed;
    if (!allowed) controller.cancel();
    controller.availabilityChanged();
  }

  room.addListener(roomChanged);
  gate.addListener(roomChanged);
  ref.onDispose(() {
    room.removeListener(roomChanged);
    gate.removeListener(roomChanged);
    controller.dispose();
  });
  return controller;
});

/// One foreground audio owner. Native capture/playback never runs alongside
/// an active LiveKit room, after sign-out, or when a route is interrupted.
class DmAudioController extends ChangeNotifier {
  DmAudioController({required this.permitted}) {
    _life = AppLifecycleListener(
      // Permission dialogs may temporarily inactivate the Flutter view.
      onInactive: () {
        if (recording ||
            playingId != null ||
            (changingRecording && !_askingPermission)) {
          cancel();
        }
      },
      onPause: cancel,
    );
  }

  final bool Function() permitted;
  static const _channel = MethodChannel('sadafm/voice_notes');
  late final AppLifecycleListener _life;
  bool recording = false, changingRecording = false, loadingPlayback = false;
  String? playingId;
  String? pausedId;
  int? playingDurationMs;
  int _pausedPositionMs = 0;
  int _basePositionMs = 0;
  DateTime? _playingSince;
  Uint8List? _cachedBytes;
  bool _nativePaused = false;
  Timer? _progressTimer;
  Object? error;

  /// Elapsed playback position, from the native-paused offset or the
  /// wall clock since playback (re)started.
  int get positionMs {
    final since = _playingSince;
    if (playingId != null && since != null) {
      final elapsed =
          _basePositionMs + DateTime.now().difference(since).inMilliseconds;
      final total = playingDurationMs;
      return total == null ? elapsed : elapsed.clamp(0, total);
    }
    return _pausedPositionMs;
  }

  bool get paused => pausedId != null;
  int _generation = 0;
  bool _disposed = false, _askingPermission = false;

  bool get available => !_disposed && permitted();
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void availabilityChanged() => _notify();

  Future<bool> startRecording() async {
    if (!available || changingRecording || recording) return false;
    cancelPlayback();
    final generation = ++_generation;
    changingRecording = true;
    error = null;
    _notify();
    try {
      _askingPermission = true;
      final granted = Platform.isIOS
          ? await _channel.invokeMethod<bool>('requestMicrophonePermission') ==
                true
          : (await Permission.microphone.request()).isGranted;
      _askingPermission = false;
      if (_disposed ||
          generation != _generation ||
          !available ||
          (WidgetsBinding.instance.lifecycleState != null &&
              WidgetsBinding.instance.lifecycleState !=
                  AppLifecycleState.resumed)) {
        return false;
      }
      if (!granted) {
        error = PlatformException(code: 'microphone_denied');
        return false;
      }
      await _channel.invokeMethod<void>('startRecording');
      if (_disposed || generation != _generation || !available) {
        await _native('cancelRecording');
        return false;
      }
      recording = true;
      return true;
    } catch (e) {
      if (!_disposed && generation == _generation) error = e;
      return false;
    } finally {
      _askingPermission = false;
      if (!_disposed && generation == _generation) {
        changingRecording = false;
        _notify();
      }
    }
  }

  Future<DmVoiceNote?> stopRecording() async {
    if (!recording || changingRecording) return null;
    final generation = _generation;
    changingRecording = true;
    _notify();
    try {
      final result = await _channel.invokeMapMethod<String, dynamic>(
        'stopRecording',
      );
      if (_disposed || generation != _generation || result == null) return null;
      return DmVoiceNote(
        result['bytes'] as Uint8List,
        result['durationMs'] as int,
      );
    } catch (e) {
      if (!_disposed && generation == _generation) error = e;
      return null;
    } finally {
      if (!_disposed && generation == _generation) {
        recording = false;
        changingRecording = false;
        _notify();
      }
    }
  }

  Future<void> play(
    String id,
    Future<Uint8List> Function() load, {
    int? durationMs,
  }) async {
    if (!available || recording || changingRecording) return;
    if (playingId == id) {
      await pause();
      return;
    }
    if (pausedId == id) {
      await resume(load);
      return;
    }
    cancelPlayback();
    final generation = ++_generation;
    playingId = id;
    playingDurationMs = durationMs;
    _basePositionMs = 0;
    _pausedPositionMs = 0;
    loadingPlayback = true;
    error = null;
    _notify();
    try {
      final bytes = await load();
      if (_disposed || generation != _generation || !available) return;
      _cachedBytes = bytes;
      loadingPlayback = false;
      _playingSince = DateTime.now();
      _startProgressTimer();
      _notify();
      await _channel.invokeMethod<void>('play', bytes);
      if (!_disposed && generation == _generation) _clearPlayback();
    } catch (e) {
      if (!_disposed && generation == _generation) {
        error = e;
        _clearPlayback();
      }
    }
  }

  void _startProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (playingId != null) _notify();
    });
  }

  void _clearPlayback() {
    _progressTimer?.cancel();
    playingId = null;
    pausedId = null;
    playingDurationMs = null;
    _playingSince = null;
    _basePositionMs = 0;
    _pausedPositionMs = 0;
    _cachedBytes = null;
    _nativePaused = false;
    loadingPlayback = false;
    _notify();
  }

  /// Pauses playback, keeping the position. Native pause is used when the
  /// platform provides it; otherwise playback stops and [resume] replays
  /// the cached note from the start (position resets on resume).
  Future<void> pause() async {
    final id = playingId;
    if (id == null || loadingPlayback) return;
    _pausedPositionMs = positionMs;
    pausedId = id;
    playingId = null;
    _playingSince = null;
    _progressTimer?.cancel();
    ++_generation;
    _notify();
    try {
      await _channel.invokeMethod<void>('pausePlayback');
      _nativePaused = true;
    } catch (_) {
      _nativePaused = false;
      await _native('stopPlayback');
    }
  }

  Future<void> resume(Future<Uint8List> Function() load) async {
    final id = pausedId;
    if (id == null || !available || recording || changingRecording) return;
    final generation = ++_generation;
    pausedId = null;
    playingId = id;
    error = null;
    if (_nativePaused) {
      _basePositionMs = _pausedPositionMs;
      _playingSince = DateTime.now();
      _startProgressTimer();
      _notify();
      try {
        await _channel.invokeMethod<void>('resumePlayback');
        if (!_disposed && generation == _generation) _clearPlayback();
      } catch (e) {
        if (!_disposed && generation == _generation) {
          error = e;
          _clearPlayback();
        }
      }
      return;
    }
    // No native pause: replay the cached bytes from the beginning.
    _basePositionMs = 0;
    _pausedPositionMs = 0;
    loadingPlayback = _cachedBytes == null;
    _notify();
    try {
      final bytes = _cachedBytes ?? await load();
      if (_disposed || generation != _generation || !available) return;
      _cachedBytes = bytes;
      loadingPlayback = false;
      _playingSince = DateTime.now();
      _startProgressTimer();
      _notify();
      await _channel.invokeMethod<void>('play', bytes);
      if (!_disposed && generation == _generation) _clearPlayback();
    } catch (e) {
      if (!_disposed && generation == _generation) {
        error = e;
        _clearPlayback();
      }
    }
  }

  Future<void> _native(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } catch (_) {
      // A stopped/deallocated native session needs no further action.
    }
  }

  void cancelPlayback({String? id}) {
    if (id != null && id != playingId && id != pausedId) return;
    if (playingId == null && pausedId == null) return;
    ++_generation;
    _clearPlayback();
    unawaited(_native('stopPlayback'));
  }

  void cancel() {
    cancelPlayback();
    if (!recording && !changingRecording) return;
    ++_generation;
    recording = false;
    changingRecording = false;
    unawaited(_native('cancelRecording'));
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    _life.dispose();
    super.dispose();
  }
}
