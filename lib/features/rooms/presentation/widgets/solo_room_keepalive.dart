import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/primary_action.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

/// Persistent, non-dismissible banner for the server's solo-room idle
/// warning. It stays until the warning clears (extension acknowledged,
/// host role lost, or the room ends) and counts down the server's 60s
/// warning window. Visibility never depends on the participant count,
/// which can lag the warning.
class SoloRoomKeepalive extends StatefulWidget {
  const SoloRoomKeepalive({
    required this.voice,
    required this.room,
    required this.myId,
    super.key,
  });

  final LiveVoice voice;
  final JoinedRoom room;
  final String myId;

  @override
  State<SoloRoomKeepalive> createState() => _SoloRoomKeepaliveState();
}

class _SoloRoomKeepaliveState extends State<SoloRoomKeepalive> {
  Timer? _ticker;
  DateTime? _deadline;
  ({String targetUserId, int? extensionMinutes})? _warning;

  /// Screen-reader announcement bucket: 30, 10 or 0 seconds. The visual
  /// countdown ticks every second, but the live region only changes at
  /// those thresholds (and expiry) instead of announcing every tick.
  int? _announcedBucket;

  bool get _visible {
    final warning = widget.voice.soloRoomIdleWarning;
    return widget.room.role == 'HOST' && warning?.targetUserId == widget.myId;
  }

  @override
  void initState() {
    super.initState();
    _syncDeadline();
  }

  @override
  void didUpdateWidget(SoloRoomKeepalive oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDeadline();
  }

  void _syncDeadline() {
    final warning = _visible ? widget.voice.soloRoomIdleWarning : null;
    final serverDeadline = widget.voice.soloRoomIdleWarningExpiresAt;
    if (warning == null) {
      _warning = null;
      _deadline = null;
      _announcedBucket = null;
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    if (_warning != warning ||
        (serverDeadline != null && serverDeadline != _deadline)) {
      if (_warning != warning) _announcedBucket = null;
      _warning = warning;
      _deadline =
          serverDeadline ?? DateTime.now().add(const Duration(seconds: 60));
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  int get _secondsLeft {
    final deadline = _deadline;
    if (deadline == null) return 60;
    final millis = deadline.difference(DateTime.now()).inMilliseconds;
    return millis <= 0 ? 0 : (millis / 1000).ceil();
  }

  @override
  Widget build(BuildContext context) {
    _syncDeadline();
    final warning = widget.voice.soloRoomIdleWarning;
    if (!_visible || warning == null) return const SizedBox.shrink();
    final voice = widget.voice;
    final minutes = warning.extensionMinutes;
    final exhausted = minutes == 0;
    final seconds = _secondsLeft;
    final tone = SadaAccent.amber.colors(context.colors);
    String messageFor(int secs) => switch (minutes) {
      0 => context.l.soloRoomNoExtensionsLeft(secs),
      final value? when value > 0 => context.l.soloRoomExtensionOffer(
        value,
        secs,
      ),
      _ => context.l.soloRoomClosingIn(secs),
    };
    final message = messageFor(seconds);
    final bucket = seconds > 30
        ? null
        : seconds > 10
        ? 30
        : seconds > 0
        ? 10
        : 0;
    if (bucket != null && bucket != _announcedBucket) {
      _announcedBucket = bucket;
    }
    final announcement = _announcedBucket == null
        ? null
        : messageFor(_announcedBucket!);
    final action = exhausted
        ? null
        : SadaPrimaryAction(
            compact: true,
            label: minutes == null
                ? context.l.stayLive
                : context.l.stayLiveMinutes(minutes),
            onPressed: voice.fresh && voice.connected && !voice.busy
                ? () async {
                    final keptAlive = await voice.keepSoloRoomAlive(
                      widget.myId,
                    );
                    if (keptAlive && context.mounted) {
                      // 204 does not prove a grant; never promise the room
                      // will stay open.
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(context.l.roomKeepaliveRequested),
                        ),
                      );
                    }
                  }
                : null,
          );
    final notice = Row(
      children: [
        Icon(Icons.timer_outlined, color: tone.onContainer),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Visual text ticks each second; only the threshold
              // announcement below is a live region.
              Text(
                message,
                style: context.text.bodySmall?.copyWith(
                  color: tone.onContainer,
                ),
              ),
              if (announcement != null)
                Semantics(
                  liveRegion: true,
                  label: announcement,
                  child: const SizedBox.shrink(),
                ),
              const SizedBox(height: Space.xxs),
              // Decorative countdown bar; the text above carries the value
              // without announcing every tick.
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: seconds / 60,
                  minHeight: 4,
                  color: tone.onContainer,
                  backgroundColor: tone.onContainer.withValues(alpha: .25),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    return Card.filled(
      margin: EdgeInsets.zero,
      color: tone.container,
      shape: SadaShapes.expressiveSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.xs,
        ),
        child: LayoutBuilder(
          builder: (context, bounds) {
            if (action == null) return notice;
            final stack =
                bounds.maxWidth < 360 || SadaLayout.stacksForLargeText(context);
            return stack
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: Space.xs,
                    children: [
                      notice,
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: action,
                      ),
                    ],
                  )
                : Row(
                    spacing: Space.sm,
                    children: [
                      Expanded(child: notice),
                      action,
                    ],
                  );
          },
        ),
      ),
    );
  }
}
