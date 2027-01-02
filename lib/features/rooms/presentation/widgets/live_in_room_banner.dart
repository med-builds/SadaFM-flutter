import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/leave_live_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_return_bar.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

/// Persistent player for a minimized live room. The app-scoped voice session
/// owns every state transition; this widget does not join, poll, or publish.
class LiveInRoomBanner extends ConsumerStatefulWidget {
  const LiveInRoomBanner({
    required this.voice,
    this.path,
    this.compact = false,
    this.includeBottomInset = true,
    super.key,
  });

  final LiveVoice voice;
  final String? path;
  final bool compact, includeBottomInset;

  @override
  ConsumerState<LiveInRoomBanner> createState() => _LiveInRoomBannerState();
}

class _LiveInRoomBannerState extends ConsumerState<LiveInRoomBanner> {
  Timer? _ticker;

  LiveVoice get voice => widget.voice;
  String? get path => widget.path;
  bool get compact => widget.compact;
  bool get includeBottomInset => widget.includeBottomInset;

  void _syncTicker(bool urgent) {
    if (urgent && _ticker == null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!urgent && _ticker != null) {
      _ticker!.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref.watch(memberProfileProvider).asData?.value?.id;
    final imageOrigin = Uri.tryParse(
      ref.watch(configurationProvider).userOrigin,
    );
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        final roomId = voice.roomId;
        if (roomId == null || path == '/room/$roomId') {
          return const SizedBox.shrink();
        }
        final joined = voice.joined?.room.id == roomId ? voice.joined : null;
        final localMicOn = voice.micOn;
        final hostMuted = myId != null && joined?.hostMuted(myId) == true;
        final onStage =
            myId != null &&
            joined != null &&
            joined.role != 'LISTENER' &&
            joined.speakers.any((speaker) => speaker.id == myId);
        final canPublish = onStage && voice.mayPublish;
        // A live local mic must always be stoppable, even if a permission or
        // connection transition has not yet finished. Unmute is fail-closed.
        final showMic =
            localMicOn ||
            hostMuted ||
            canPublish ||
            (onStage && !voice.connected);
        final canToggleMic =
            localMicOn ||
            (canPublish &&
                !hostMuted &&
                voice.connected &&
                voice.fresh &&
                !voice.busy);

        final (connectionIcon, connectionLabel, connectionColor) = switch ((
          voice.reconnecting || (voice.connected && !voice.fresh),
          voice.connected,
          voice.busy,
          joined != null,
          voice.error != null,
        )) {
          (true, _, _, _, _) => (
            Icons.sync,
            context.l.reconnecting,
            context.colors.onSurfaceVariant,
          ),
          (_, true, _, _, _) => (
            Icons.sensors,
            context.l.connected,
            context.colors.primary,
          ),
          (_, _, true, _, _) => (
            Icons.sync,
            context.l.joining,
            context.colors.onSurfaceVariant,
          ),
          (_, _, _, true, _) => (
            Icons.wifi_off,
            context.l.roomBannerAudioLost,
            context.colors.error,
          ),
          (_, _, _, _, true) => (
            Icons.wifi_off,
            context.l.roomBannerAudioFailed,
            context.colors.error,
          ),
          _ => (
            Icons.headset_off,
            context.l.roomBannerAudioNotConnected,
            context.colors.onSurfaceVariant,
          ),
        };

        final micLabel = localMicOn
            ? context.l.mute
            : hostMuted
            ? context.l.roomBannerMutedByHost
            : !voice.connected
            ? (voice.reconnecting || voice.busy
                  ? context.l.roomBannerMicConnecting
                  : context.l.roomBannerMicDisconnected)
            : !voice.fresh || voice.busy
            ? context.l.roomBannerMicWaiting
            : context.l.unmute;
        final micStatus = localMicOn
            ? context.l.micOn
            : !voice.connected
            ? null
            : hostMuted
            ? context.l.roomBannerMutedByHost
            : !voice.fresh
            ? null
            : canPublish
            ? context.l.micOff
            : context.l.listeners;

        // Prefer the current host ID and roster over possibly older room
        // directory metadata (for example during host handoff).
        final hostId = joined?.hostId;
        final host = joined?.speakers
            .where((speaker) => speaker.id == hostId)
            .firstOrNull;
        final sameHost = joined?.room.hostId == hostId;
        final hostName =
            host?.name ??
            (sameHost ? joined?.room.host : null) ??
            context.l.host;
        final hostAvatar =
            host?.avatarUrl ?? (sameHost ? joined?.room.hostAvatarUrl : null);
        final hostPath = hostId == null
            ? null
            : '/people/${Uri.encodeComponent(hostId)}';

        // Urgent states must be actionable without reopening the room:
        // a solo-room keepalive warning (with Stay live) and a denied
        // microphone permission (with Open settings / retry).
        final warning = voice.soloRoomIdleWarning;
        final keepaliveUrgent =
            myId != null &&
            joined?.role == 'HOST' &&
            warning?.targetUserId == myId;
        final micDenied =
            voice.error == MicrophoneFailure.permissionDenied && !localMicOn;
        _syncTicker(keepaliveUrgent);
        final deadline = voice.soloRoomIdleWarningExpiresAt;
        final secondsLeft = deadline == null
            ? 60
            : (deadline.difference(DateTime.now()).inMilliseconds / 1000)
                  .ceil()
                  .clamp(0, 60);
        Widget? urgentStrip;
        if (keepaliveUrgent) {
          final minutes = warning!.extensionMinutes;
          final tone = SadaAccent.amber.colors(context.colors);
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-keepalive'),
            icon: Icons.timer_outlined,
            color: tone.container,
            onColor: tone.onContainer,
            message: switch (minutes) {
              0 => context.l.soloRoomNoExtensionsLeft(secondsLeft),
              final value? when value > 0 => context.l.soloRoomExtensionOffer(
                value,
                secondsLeft,
              ),
              _ => context.l.soloRoomClosingIn(secondsLeft),
            },
            actions: [
              if (minutes != 0)
                FilledButton(
                  key: const ValueKey('mini-room-stay-live'),
                  onPressed: voice.fresh && voice.connected && !voice.busy
                      ? () async {
                          final kept = await voice.keepSoloRoomAlive(myId);
                          if (kept && context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(context.l.roomKeepaliveRequested),
                              ),
                            );
                          }
                        }
                      : null,
                  child: Text(
                    minutes == null
                        ? context.l.stayLive
                        : context.l.stayLiveMinutes(minutes),
                  ),
                ),
            ],
          );
        } else if (micDenied) {
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-mic-denied'),
            icon: Icons.mic_off_outlined,
            color: context.colors.errorContainer,
            onColor: context.colors.onErrorContainer,
            message: context.l.micPermissionHelp,
            actions: [
              FilledButton.tonal(
                key: const ValueKey('mini-room-open-settings'),
                onPressed: () async {
                  final opened = await openAppSettings();
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(context.l.appSettingsUnavailable)),
                    );
                  }
                },
                child: Text(context.l.openAppSettings),
              ),
              if (canPublish && !hostMuted)
                TextButton(
                  key: const ValueKey('mini-room-mic-retry'),
                  onPressed: voice.connected && voice.fresh && !voice.busy
                      ? () => voice.microphone(true)
                      : null,
                  child: Text(context.l.tryAgain),
                ),
            ],
          );
        } else if (myId != null &&
            joined != null &&
            (voice.microMicInvite != null || joined.invited(myId))) {
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-invite'),
            icon: Icons.record_voice_over_outlined,
            color: context.colors.primaryContainer,
            onColor: context.colors.onPrimaryContainer,
            message: context.l.microMicInviteTitle,
            actions: [
              FilledButton(
                key: const ValueKey('mini-room-invite-return'),
                onPressed: () =>
                    context.push('/room/${Uri.encodeComponent(roomId)}'),
                child: Text(context.l.joinStage),
              ),
            ],
          );
        } else if (myId != null &&
            joined != null &&
            joined.activityTurnUserId == myId &&
            joined.role != 'LISTENER') {
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-turn'),
            icon: Icons.bolt_outlined,
            color: context.colors.primaryContainer,
            onColor: context.colors.onPrimaryContainer,
            message: context.l.activityYourTurn,
            actions: [
              FilledButton(
                key: const ValueKey('mini-room-turn-return'),
                onPressed: () =>
                    context.push('/room/${Uri.encodeComponent(roomId)}'),
                child: Text(context.l.returnRoom),
              ),
            ],
          );
        } else if (myId != null &&
            joined != null &&
            joined.queue.any((person) => person.id == myId)) {
          final position =
              joined.queue.indexWhere((person) => person.id == myId) + 1;
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-queue'),
            icon: Icons.back_hand_outlined,
            color: context.colors.secondaryContainer,
            onColor: context.colors.onSecondaryContainer,
            message: context.l.roomQueuePosition(position),
            actions: [
              FilledButton.tonal(
                key: const ValueKey('mini-room-queue-return'),
                onPressed: () =>
                    context.push('/room/${Uri.encodeComponent(roomId)}'),
                child: Text(context.l.returnRoom),
              ),
            ],
          );
        }

        final bar = RoomReturnBar(
          key: const ValueKey('live-room-return-bar'),
          includeBottomInset: includeBottomInset,
          compact: compact,
          title: joined?.room.title ?? context.l.returnRoom,
          icon: voice.connected ? Icons.graphic_eq : Icons.headset_off,
          speakerActivity: voice.connected && joined != null
              ? Listenable.merge(
                  joined.speakers.map(
                    (speaker) => voice.participantListenable(speaker.id),
                  ),
                )
              : null,
          isSomeoneSpeaking: () =>
              voice.connected &&
              joined?.speakers.any(
                    (speaker) =>
                        voice.participantIsSpeaking(speaker.id) == true &&
                        voice.participantIsMuted(speaker.id) != true &&
                        !joined.hostMuted(speaker.id),
                  ) ==
                  true,
          onReturn: () {
            if (voice.roomId == roomId) {
              context.push('/room/${Uri.encodeComponent(roomId)}');
            }
          },
          hostAction: hostPath == null || path == hostPath
              ? null
              : IconButton(
                  key: const ValueKey('mini-room-host'),
                  tooltip: context.l.roomBannerHostProfile(hostName),
                  onPressed: () {
                    if (voice.roomId == roomId &&
                        voice.joined?.hostId == hostId) {
                      context.push(hostPath);
                    }
                  },
                  style: IconButton.styleFrom(
                    backgroundColor: context.colors.secondaryContainer,
                    shape: CircleBorder(
                      side: BorderSide(color: context.colors.outlineVariant),
                    ),
                    padding: EdgeInsets.zero,
                  ),
                  icon: ExcludeSemantics(
                    child: PersonAvatar(
                      hostName,
                      radius: Space.page,
                      imageUrl: hostAvatar,
                      imageOrigin: imageOrigin,
                    ),
                  ),
                ),
          status: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Hierarchy: title (bar), then language · live count · host,
              // then connection + mic/listening. One primary action: return.
              if (joined != null)
                Text(
                  [
                    languageLabel(context, joined.room.language),
                    context.l.roomAttendance(joined.room.count),
                    context.l.roomHostedBy(hostName),
                  ].join(' · '),
                  style: context.text.bodySmall?.copyWith(
                    color: context.colors.onSurfaceVariant,
                  ),
                ),
              Wrap(
                spacing: Space.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: SadaStateArrival(
                      identity: roomId,
                      ready:
                          voice.connected && voice.fresh && !voice.reconnecting,
                      accent: SadaEnergy.electricAqua,
                      child: SadaStatusCue(
                        icon: connectionIcon,
                        label: connectionLabel,
                        color: connectionColor,
                      ),
                    ),
                  ),
                  if (micStatus != null)
                    Text(
                      micStatus,
                      style: context.text.labelMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            if (showMic)
              RoomReturnAction(
                buttonKey: const ValueKey('mini-room-mic'),
                tooltip: micLabel,
                icon: localMicOn ? Icons.mic : Icons.mic_off_outlined,
                active: localMicOn,
                onPressed: canToggleMic
                    ? () {
                        if (voice.roomId != roomId ||
                            voice.micOn != localMicOn) {
                          return;
                        }
                        voice.microphone(!localMicOn);
                      }
                    : null,
              ),
            if (myId != null)
              RoomReturnAction(
                buttonKey: const ValueKey('mini-room-leave'),
                tooltip: context.l.roomLeave,
                icon: Icons.call_end_outlined,
                destructive: true,
                onPressed: voice.busy
                    ? null
                    : () async {
                        if (voice.roomId == roomId) {
                          await leaveLiveRoom(
                            context,
                            voice,
                            myId,
                            confirm: true,
                          );
                        }
                      },
              ),
          ],
        );
        if (urgentStrip == null) return bar;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [urgentStrip, bar],
        );
      },
    );
  }

  Widget _urgentStrip(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required Color color,
    required Color onColor,
    required String message,
    required List<Widget> actions,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(Space.sm, Space.xs, Space.sm, 0),
    child: Card.filled(
      key: key,
      margin: EdgeInsets.zero,
      color: color,
      shape: SadaShapes.expressiveSurface,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.xs,
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: Space.sm,
          runSpacing: Space.xxs,
          children: [
            Icon(icon, color: onColor),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: context.text.bodySmall?.copyWith(color: onColor),
                ),
              ),
            ),
            ...actions,
          ],
        ),
      ),
    ),
  );
}
