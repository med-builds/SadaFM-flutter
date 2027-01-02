import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/dm_models.dart';
import '../providers/dm_voice_player_controller.dart';
import '../providers/dm_voice_recorder_controller.dart';

String formatVoiceDuration(int milliseconds) {
  final totalSeconds = (milliseconds / 1000).round().clamp(0, 3599);
  final mins = totalSeconds ~/ 60;
  final secs = totalSeconds % 60;
  return '$mins:${secs.toString().padLeft(2, '0')}';
}

/// Inline M3 Expressive voice-note player inside DM message bubbles.
final class DmVoiceNoteBubble extends ConsumerWidget {
  const DmVoiceNoteBubble({
    required this.message,
    required this.foregroundColor,
    super.key,
  });

  final DmMessage message;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(dmVoicePlayerProvider);
    final isActive = player.activeKey == message.id;
    final isPlaying = isActive && player.playing;
    final isLoading = isActive && player.loading;
    final progress = isActive ? player.progress : 0.0;
    final displayMs = isActive && player.position > Duration.zero
        ? player.position.inMilliseconds
        : (message.voiceDurationMs ?? player.duration.inMilliseconds);

    final peaks = (message.voiceWaveform != null && message.voiceWaveform!.isNotEmpty)
        ? message.voiceWaveform!.map((p) => (p > 1 ? p / 100 : p).clamp(0.12, 1.0)).toList()
        : const <double>[
            0.3, 0.55, 0.8, 0.45, 0.7, 0.9, 0.5, 0.65,
            0.4, 0.85, 0.6, 0.35, 0.75, 0.5, 0.4, 0.6,
          ];

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: isPlaying ? 'Pause voice note' : 'Play voice note',
          onPressed: isLoading
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  unawaited(
                    ref.read(dmVoicePlayerProvider.notifier).toggleMessage(
                          message.id,
                          fallbackDurationMs: message.voiceDurationMs,
                        ),
                  );
                },
          icon: isLoading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: foregroundColor,
                  ),
                )
              : Icon(
                  isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: foregroundColor,
                ),
        ),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _WaveformBarStrip(
                peaks: peaks,
                progress: progress,
                activeColor: foregroundColor,
                inactiveColor: foregroundColor.withValues(alpha: 0.32),
                onSeek: isActive
                    ? (ratio) => unawaited(
                          ref.read(dmVoicePlayerProvider.notifier).seekRatio(ratio),
                        )
                    : null,
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatVoiceDuration(displayMs),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: foregroundColor.withValues(alpha: 0.85),
                        ),
                  ),
                  if (isActive) ...[
                    const SizedBox(width: 8),
                    InkWell(
                      borderRadius: BorderRadius.circular(999),
                      onTap: () {
                        HapticFeedback.selectionClick();
                        unawaited(
                          ref.read(dmVoicePlayerProvider.notifier).cycleSpeed(),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          '${player.speed == player.speed.roundToDouble() ? player.speed.toInt() : player.speed}x',
                          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                                color: foregroundColor,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Bottom composer dock for recording, previewing, and sending a DM voice note.
final class DmVoiceRecorderDock extends ConsumerWidget {
  const DmVoiceRecorderDock({
    required this.conversationId,
    required this.onSent,
    this.replyToMessageId,
    super.key,
  });

  final String conversationId;
  final String? replyToMessageId;
  final VoidCallback onSent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rec = ref.watch(dmVoiceRecorderProvider);
    final player = ref.watch(dmVoicePlayerProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final draft = rec.draft;
    final isUploading = rec.phase == VoiceRecorderPhase.uploading;
    final isRecording = rec.phase == VoiceRecorderPhase.recording;
    final isDraftPlaying =
        draft != null && player.activeKey == 'draft:${draft.filePath}' && player.playing;

    return Material(
      color: scheme.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          children: [
            IconButton(
              tooltip: draft != null ? 'Discard voice note' : 'Cancel recording',
              onPressed: isUploading
                  ? null
                  : () {
                      HapticFeedback.lightImpact();
                      unawaited(ref.read(dmVoiceRecorderProvider.notifier).cancel());
                    },
              icon: Icon(Icons.delete_outline, color: scheme.error),
            ),
            if (draft != null) ...[
              IconButton(
                tooltip: isDraftPlaying ? 'Pause preview' : 'Preview voice note',
                onPressed: isUploading
                    ? null
                    : () {
                        HapticFeedback.selectionClick();
                        unawaited(
                          ref.read(dmVoicePlayerProvider.notifier).toggleLocalDraft(
                                draft.filePath,
                                durationMs: draft.durationMs,
                              ),
                        );
                      },
                icon: Icon(
                  isDraftPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _WaveformBarStrip(
                      peaks: draft.waveform
                          .map((p) => (p / 100).clamp(0.12, 1.0))
                          .toList(),
                      progress: player.activeKey == 'draft:${draft.filePath}'
                          ? player.progress
                          : 0,
                      activeColor: scheme.primary,
                      inactiveColor: scheme.onSurfaceVariant.withValues(alpha: 0.3),
                      onSeek: player.activeKey == 'draft:${draft.filePath}'
                          ? (r) => unawaited(
                                ref.read(dmVoicePlayerProvider.notifier).seekRatio(r),
                              )
                          : null,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      formatVoiceDuration(draft.durationMs),
                      style: text.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Send voice note',
                onPressed: isUploading
                    ? null
                    : () async {
                        HapticFeedback.mediumImpact();
                        final ok = await ref
                            .read(dmVoiceRecorderProvider.notifier)
                            .sendDraft(
                              conversationId: conversationId,
                              replyToMessageId: replyToMessageId,
                            );
                        if (ok) onSent();
                      },
                icon: isUploading
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.send),
              ),
            ] else ...[
              Icon(Icons.fiber_manual_record, size: 14, color: scheme.error),
              const SizedBox(width: 8),
              Text(
                formatVoiceDuration(rec.elapsedMs),
                style: text.titleSmall,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _WaveformBarStrip(
                  peaks: rec.livePeaks.isEmpty ? const [0.15, 0.2, 0.15] : rec.livePeaks,
                  progress: 1.0,
                  activeColor: scheme.primary,
                  inactiveColor: scheme.onSurfaceVariant.withValues(alpha: 0.3),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Stop recording',
                onPressed: isRecording
                    ? () {
                        HapticFeedback.mediumImpact();
                        unawaited(
                          ref.read(dmVoiceRecorderProvider.notifier).stopToPreview(),
                        );
                      }
                    : null,
                icon: const Icon(Icons.stop_rounded),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

final class _WaveformBarStrip extends StatelessWidget {
  const _WaveformBarStrip({
    required this.peaks,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    this.onSeek,
  });

  final List<double> peaks;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double>? onSeek;

  @override
  Widget build(BuildContext context) {
    final bars = peaks.length > 28 ? peaks.sublist(peaks.length - 28) : peaks;
    if (bars.isEmpty) return const SizedBox(height: 28);
    const barWidth = 3.0;
    const gapWidth = 2.5;
    final totalWidth = bars.length * barWidth + (bars.length - 1) * gapWidth;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: onSeek == null
          ? null
          : (details) {
              final raw = (details.localPosition.dx / totalWidth).clamp(0.0, 1.0);
              onSeek!(isRtl ? 1.0 - raw : raw);
            },
      child: SizedBox(
        width: totalWidth,
        height: 28,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (var i = 0; i < bars.length; i++) ...[
              Container(
                width: barWidth,
                height: (bars[i].clamp(0.12, 1.0) * 24).clamp(4.0, 24.0),
                decoration: BoxDecoration(
                  color: (i / bars.length) <= progress
                      ? activeColor
                      : inactiveColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              if (i != bars.length - 1) const SizedBox(width: gapWidth),
            ],
          ],
        ),
      ),
    );
  }
}
