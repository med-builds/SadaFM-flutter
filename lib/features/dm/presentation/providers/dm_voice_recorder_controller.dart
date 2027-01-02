import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../../../../core/audio/audio_focus_coordinator.dart';
import '../../../../core/http/api_error.dart';
import '../../data/dm_api.dart';
import '../../models/dm_models.dart';
import 'dm_sync_controller.dart';
import 'dm_voice_player_controller.dart';

/// Matches `DM_LIMITS` in `SadaFM-frontend/src/app/features/dm/constants/dm.constants.ts`.
abstract final class DmVoiceLimits {
  static const int minDurationMs = 500;
  static const int maxDurationMs = 120000;
  static const int maxBytes = 5 * 1024 * 1024;
  static const int maxWaveformPeaks = 48;
  static const String contentType = 'audio/mp4';
}

enum VoiceRecorderPhase { idle, requesting, recording, preview, uploading }

final class RecordedVoiceDraft {
  const RecordedVoiceDraft({
    required this.filePath,
    required this.durationMs,
    required this.sizeBytes,
    required this.waveform,
  });

  final String filePath;
  final int durationMs;
  final int sizeBytes;
  final List<double> waveform;
}

final class DmVoiceRecorderState {
  const DmVoiceRecorderState({
    this.phase = VoiceRecorderPhase.idle,
    this.elapsedMs = 0,
    this.livePeaks = const [],
    this.draft,
    this.error,
  });

  final VoiceRecorderPhase phase;
  final int elapsedMs;
  final List<double> livePeaks;
  final RecordedVoiceDraft? draft;
  final String? error;

  bool get isActive => phase != VoiceRecorderPhase.idle;

  DmVoiceRecorderState copyWith({
    VoiceRecorderPhase? phase,
    int? elapsedMs,
    List<double>? livePeaks,
    RecordedVoiceDraft? draft,
    bool clearDraft = false,
    String? error,
    bool clearError = false,
  }) {
    return DmVoiceRecorderState(
      phase: phase ?? this.phase,
      elapsedMs: elapsedMs ?? this.elapsedMs,
      livePeaks: livePeaks ?? this.livePeaks,
      draft: clearDraft ? null : (draft ?? this.draft),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// Manages microphone recording (`record: ^7.2.0`), live amplitude sampling,
/// 48-peak waveform downsampling, AudioFocus coordination, and 3-step presigned upload.
final class DmVoiceRecorderController extends Notifier<DmVoiceRecorderState> {
  late final AudioRecorder _recorder;
  Timer? _ticker;
  DateTime? _startedAt;
  final List<double> _rawPeaks = [];

  @override
  DmVoiceRecorderState build() {
    _recorder = AudioRecorder();

    ref.read(audioFocusCoordinatorProvider.notifier).registerHandlers(
          cancelDmRecording: () => unawaited(cancel()),
        );

    ref.onDispose(() {
      _ticker?.cancel();
      unawaited(_recorder.dispose());
    });

    return const DmVoiceRecorderState();
  }

  Future<void> startRecording() async {
    if (state.phase != VoiceRecorderPhase.idle) return;

    state = const DmVoiceRecorderState(phase: VoiceRecorderPhase.requesting);
    try {
      final hasPerm = await _recorder.hasPermission();
      if (!ref.mounted) return;
      if (!hasPerm) {
        state = const DmVoiceRecorderState(
          error: 'Microphone permission is required to record voice notes.',
        );
        return;
      }

      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .claimForDmVoiceNote(recording: true);

      final dir = await getTemporaryDirectory();
      final outPath =
          '${dir.path}/sada_rec_${DateTime.now().millisecondsSinceEpoch}.m4a';

      _rawPeaks.clear();
      _startedAt = DateTime.now();

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 48000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: outPath,
      );

      if (!ref.mounted) return;
      state = const DmVoiceRecorderState(phase: VoiceRecorderPhase.recording);

      _ticker?.cancel();
      _ticker = Timer.periodic(
        const Duration(milliseconds: 100),
        (_) => unawaited(_sampleTick()),
      );
    } catch (error) {
      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .release(AudioOwner.dmVoiceNoteRecording);
      if (ref.mounted) {
        state = const DmVoiceRecorderState(
          error: "Couldn't start voice recording.",
        );
      }
    }
  }

  Future<void> _sampleTick() async {
    if (!ref.mounted || state.phase != VoiceRecorderPhase.recording) return;
    final elapsed = _startedAt == null
        ? 0
        : DateTime.now().difference(_startedAt!).inMilliseconds;

    if (elapsed >= DmVoiceLimits.maxDurationMs) {
      await stopToPreview();
      return;
    }

    double normalized = 0.15;
    try {
      final amp = await _recorder.getAmplitude();
      // Map dBFS (-60..0) to 0.08..1.0 for clean visual bars.
      normalized = ((amp.current + 60) / 60).clamp(0.08, 1.0);
    } catch (e) {
      debugPrint('Voice recorder amplitude sample failed: $e');
    }

    _rawPeaks.add(normalized);
    if (!ref.mounted || state.phase != VoiceRecorderPhase.recording) return;
    final recent = _rawPeaks.length > 24
        ? _rawPeaks.sublist(_rawPeaks.length - 24)
        : List<double>.from(_rawPeaks);
    state = state.copyWith(elapsedMs: elapsed, livePeaks: recent);
  }

  Future<void> stopToPreview() async {
    if (state.phase != VoiceRecorderPhase.recording) return;
    _ticker?.cancel();
    _ticker = null;

    final elapsedMs = _startedAt == null
        ? state.elapsedMs
        : DateTime.now().difference(_startedAt!).inMilliseconds;

    try {
      final path = await _recorder.stop();
      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .release(AudioOwner.dmVoiceNoteRecording);

      if (!ref.mounted) return;
      if (path == null || elapsedMs < DmVoiceLimits.minDurationMs) {
        if (path != null) await _deleteFileQuietly(path);
        state = const DmVoiceRecorderState(
          error: 'Voice note is too short.',
        );
        return;
      }

      final file = File(path);
      final sizeBytes = await file.length();
      if (!ref.mounted) return;
      if (sizeBytes <= 0 || sizeBytes > DmVoiceLimits.maxBytes) {
        await _deleteFileQuietly(path);
        state = const DmVoiceRecorderState(
          error: 'Voice note exceeds the 5 MB limit.',
        );
        return;
      }

      final waveform = _downsampleWaveform(_rawPeaks);
      state = DmVoiceRecorderState(
        phase: VoiceRecorderPhase.preview,
        elapsedMs: elapsedMs,
        draft: RecordedVoiceDraft(
          filePath: path,
          durationMs: elapsedMs.clamp(
            DmVoiceLimits.minDurationMs,
            DmVoiceLimits.maxDurationMs,
          ),
          sizeBytes: sizeBytes,
          waveform: waveform,
        ),
      );
    } catch (_) {
      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .release(AudioOwner.dmVoiceNoteRecording);
      if (ref.mounted) {
        state = const DmVoiceRecorderState(
          error: "Couldn't finish recording.",
        );
      }
    }
  }

  Future<void> cancel() async {
    _ticker?.cancel();
    _ticker = null;
    final draftPath = state.draft?.filePath;
    if (state.phase == VoiceRecorderPhase.recording) {
      try {
        await _recorder.cancel();
      } catch (e) {
        debugPrint('Voice recorder cancel failed: $e');
      }
      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .release(AudioOwner.dmVoiceNoteRecording);
    }
    if (draftPath != null) {
      await ref.read(dmVoicePlayerProvider.notifier).stop();
      await _deleteFileQuietly(draftPath);
    }
    if (ref.mounted) state = const DmVoiceRecorderState();
  }

  Future<bool> sendDraft({
    required String conversationId,
    String? replyToMessageId,
  }) async {
    final draft = state.draft;
    if (draft == null || state.phase != VoiceRecorderPhase.preview) return false;

    await ref.read(dmVoicePlayerProvider.notifier).stop();
    state = state.copyWith(phase: VoiceRecorderPhase.uploading, clearError: true);

    try {
      final api = ref.read(dmApiProvider);
      final bytes = await File(draft.filePath).readAsBytes();
      final grant = await api.requestVoiceUpload(
        conversationId,
        contentType: DmVoiceLimits.contentType,
        sizeBytes: bytes.length,
        durationMs: draft.durationMs,
      );
      await api.uploadVoiceBytes(
        grant,
        bytes,
        contentType: DmVoiceLimits.contentType,
      );
      await api.send(
        conversationId,
        DmSendVoiceNote(
          clientMsgId: _generateClientMsgId(),
          mediaObjectKey: grant.mediaObjectKey,
          voiceDurationMs: draft.durationMs,
          voiceCodec: DmVoiceLimits.contentType,
          voiceWaveform: draft.waveform,
          replyToMessageId: replyToMessageId,
        ),
      );
      await _deleteFileQuietly(draft.filePath);
      if (ref.mounted) state = const DmVoiceRecorderState();
      await ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread();
      return true;
    } catch (error) {
      if (!ref.mounted) return false;
      final failure = describeHttpFailure(error, "Couldn't send voice note.");
      state = state.copyWith(
        phase: VoiceRecorderPhase.preview,
        error: failure.message,
      );
      return false;
    }
  }

  void clearError() {
    if (state.error != null) state = state.copyWith(clearError: true);
  }

  List<double> _downsampleWaveform(List<double> raw) {
    if (raw.isEmpty) {
      return List<double>.filled(16, 25);
    }
    const target = DmVoiceLimits.maxWaveformPeaks;
    if (raw.length <= target) {
      return raw.map((v) => (v * 100).roundToDouble()).toList();
    }
    final step = raw.length / target;
    return List<double>.generate(target, (i) {
      final start = (i * step).floor();
      final end = ((i + 1) * step).ceil().clamp(start + 1, raw.length);
      var peak = 0.0;
      for (var j = start; j < end; j++) {
        if (raw[j] > peak) peak = raw[j];
      }
      return (peak * 100).roundToDouble();
    });
  }

  String _generateClientMsgId() {
    final rand = Random.secure();
    final bytes = List<int>.generate(12, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _deleteFileQuietly(String path) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (e) {
      debugPrint('Voice draft cleanup failed: $e');
    }
  }
}

final dmVoiceRecorderProvider =
    NotifierProvider<DmVoiceRecorderController, DmVoiceRecorderState>(
  DmVoiceRecorderController.new,
);
