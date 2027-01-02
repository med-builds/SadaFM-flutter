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

  /// Urgent-strip priority (lower wins; 5 = none) and the shared-axis
  /// direction of the last swap, so a mid-transition rebuild cannot flip
  /// the in-flight slide.
  int _urgentRank = 5;
  int _urgentDirection = 1;

  /// Keepalive screen-reader bucket (30/10/0s), mirroring the in-room
  /// banner: the visual countdown ticks each second without announcing
  /// every tick.
  int? _announcedBucket;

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
          _syncTicker(false);
          _urgentRank = 5;
          _announcedBucket = null;
          return _presence(
            context,
            const SizedBox.shrink(key: ValueKey('banner-empty')),
          );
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
        var urgentRank = 5;
        if (keepaliveUrgent) {
          urgentRank = 0;
          final minutes = warning!.extensionMinutes;
          final tone = SadaAccent.amber.colors(context.colors);
          // Final 10s shift amber -> error with an animated container/text
          // transition; the label and timer icon carry the state without
          // relying on color alone.
          final critical = secondsLeft <= 10;
          final stripColor = critical
              ? context.colors.errorContainer
              : tone.container;
          final stripOnColor = critical
              ? context.colors.onErrorContainer
              : tone.onContainer;
          String messageFor(int secs) => switch (minutes) {
            0 => context.l.soloRoomNoExtensionsLeft(secs),
            final value? when value > 0 => context.l.soloRoomExtensionOffer(
              value,
              secs,
            ),
            _ => context.l.soloRoomClosingIn(secs),
          };
          final bucket = secondsLeft > 30
              ? null
              : secondsLeft > 10
              ? 30
              : secondsLeft > 0
              ? 10
              : 0;
          if (bucket != null) _announcedBucket = bucket;
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-keepalive'),
            slotKey: const ValueKey('urgent-keepalive'),
            icon: Icons.timer_outlined,
            color: stripColor,
            onColor: stripOnColor,
            message: messageFor(secondsLeft),
            tabularNumbers: true,
            // Empty until the first bucket: visual ticks stay silent.
            announce: _announcedBucket == null
                ? ''
                : messageFor(_announcedBucket!),
            footer: ExcludeSemantics(
              child: TweenAnimationBuilder<double>(
                // Retargets each tick, so the bar drains continuously
                // instead of jumping once per second.
                tween: Tween(end: secondsLeft / 60),
                duration: SadaMotion.duration(
                  context,
                  const Duration(seconds: 1),
                ),
                curve: SadaMotion.standardDecelerate,
                builder: (context, value, _) => LinearProgressIndicator(
                  key: const ValueKey('mini-room-keepalive-progress'),
                  value: value.clamp(0, 1),
                  minHeight: 4,
                  color: stripOnColor,
                  backgroundColor: stripOnColor.withValues(alpha: .25),
                ),
              ),
            ),
            actions: [
              if (minutes != 0)
                _PressScale(
                  child: FilledButton(
                    key: const ValueKey('mini-room-stay-live'),
                    onPressed: voice.fresh && voice.connected && !voice.busy
                        ? () async {
                            final kept = await voice.keepSoloRoomAlive(myId);
                            if (kept && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    context.l.roomKeepaliveRequested,
                                  ),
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
                ),
            ],
          );
        } else if (micDenied) {
          urgentRank = 1;
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-mic-denied'),
            slotKey: const ValueKey('urgent-mic-denied'),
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
          urgentRank = 2;
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-invite'),
            slotKey: const ValueKey('urgent-invite'),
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
          urgentRank = 3;
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-turn'),
            slotKey: const ValueKey('urgent-turn'),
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
          urgentRank = 4;
          urgentStrip = _urgentStrip(
            context,
            key: const ValueKey('mini-room-queue'),
            slotKey: const ValueKey('urgent-queue'),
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
                      child: _crossfade(
                        context,
                        child: SadaStatusCue(
                          key: ValueKey('connection-$connectionIcon'),
                          icon: connectionIcon,
                          label: connectionLabel,
                          color: connectionColor,
                        ),
                      ),
                    ),
                  ),
                  if (micStatus != null)
                    _crossfade(
                      context,
                      child: Text(
                        micStatus,
                        key: ValueKey('mic-status-$micStatus'),
                        style: context.text.labelMedium?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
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
        if (!keepaliveUrgent) _announcedBucket = null;
        if (urgentRank != _urgentRank) {
          // More urgent content arrives from below (forward); clearing or
          // de-escalating leaves upward, matching the priority change.
          _urgentDirection = urgentRank < _urgentRank ? 1 : -1;
          _urgentRank = urgentRank;
        }
        return _presence(
          context,
          Column(
            key: ValueKey('banner-$roomId'),
            mainAxisSize: MainAxisSize.min,
            children: [
              // Expand/minimize: swaps slide on a shared axis while the
              // presence AnimatedSize grows/shrinks the whole banner with
              // the bar anchored below (nested AnimatedSize is avoided:
              // it re-dirties itself during layout).
              SadaMotion.sharedAxis(
                context,
                direction: _urgentDirection,
                child:
                    urgentStrip ??
                    const SizedBox.shrink(key: ValueKey('urgent-none')),
              ),
              bar,
            ],
          ),
        );
      },
    );
  }

  /// Banner entrance/exit: session start or minimize slides the player
  /// up with emphasized deceleration; leaving/expanding into the room
  /// accelerates it away. The outer tween covers first mount (switcher
  /// does not animate its initial child); the switcher covers later
  /// appear/disappear. Reduce Motion cuts straight to the final state.
  Widget _presence(BuildContext context, Widget child) {
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: SadaMotion.duration(context, SadaMotion.emphasized),
      curve: SadaMotion.emphasizedDecelerate,
      builder: (context, value, inner) => Opacity(
        opacity: value.clamp(0, 1),
        child: Transform.translate(
          offset: Offset(0, (1 - value) * Space.xl),
          child: inner,
        ),
      ),
      // No AnimatedSize under Reduce Motion: a zero-duration size
      // animation re-dirties itself during layout, and the size change
      // should be a static cut anyway.
      child: _maybeAnimatedSize(
        context,
        AnimatedSwitcher(
          duration: reduceMotion ? Duration.zero : SadaMotion.emphasized,
          reverseDuration: reduceMotion ? Duration.zero : SadaMotion.standard,
          switchInCurve: SadaMotion.emphasizedDecelerate,
          switchOutCurve: SadaMotion.emphasizedAccelerate,
          layoutBuilder: (current, previous) => Stack(
            alignment: Alignment.bottomCenter,
            children: [...previous, ?current],
          ),
          transitionBuilder: (child, animation) {
            final leaving = animation.status == AnimationStatus.reverse;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.35),
                  end: Offset.zero,
                ).animate(animation),
                child: leaving
                    ? IgnorePointer(child: ExcludeSemantics(child: child))
                    : child,
              ),
            );
          },
          child: child,
        ),
      ),
    );
  }

  Widget _maybeAnimatedSize(BuildContext context, Widget child) =>
      SadaMotion.shouldReduceMotion(context)
      ? child
      : LayoutBuilder(
          // Keyed by width: rotation/resize snaps to the new size instead
          // of animating the old height past the new bounds (flex
          // overflow); urgent-strip growth at one width still animates.
          builder: (context, constraints) => AnimatedSize(
            key: ValueKey(constraints.maxWidth.round()),
            duration: SadaMotion.emphasized,
            curve: SadaMotion.emphasizedDecelerate,
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.hardEdge,
            child: child,
          ),
        );

  /// Fade-through for inline status cues sized by the incoming child
  /// only, so the outgoing cue never inflates the row or moves the
  /// return target mid-swap.
  Widget _crossfade(BuildContext context, {required Widget child}) {
    if (SadaMotion.shouldReduceMotion(context)) return child;
    return AnimatedSwitcher(
      duration: SadaMotion.standard,
      switchInCurve: SadaMotion.emphasizedDecelerate,
      switchOutCurve: SadaMotion.emphasizedAccelerate,
      layoutBuilder: (current, previous) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          for (final outgoing in previous)
            PositionedDirectional(start: 0, top: 0, bottom: 0, child: outgoing),
          ?current,
        ],
      ),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
          alignment: Directionality.of(context) == TextDirection.rtl
              ? Alignment.centerRight
              : Alignment.centerLeft,
          child: child,
        ),
      ),
      child: child,
    );
  }

  Widget _urgentStrip(
    BuildContext context, {
    required Key key,
    required Key slotKey,
    required IconData icon,
    required Color color,
    required Color onColor,
    required String message,
    required List<Widget> actions,
    Widget? footer,
    bool tabularNumbers = false,
    String? announce,
  }) => Padding(
    key: slotKey,
    padding: const EdgeInsets.fromLTRB(Space.sm, Space.xs, Space.sm, 0),
    child: AnimatedContainer(
      key: key,
      duration: SadaMotion.duration(context, SadaMotion.emphasized),
      curve: SadaMotion.effectsCurve,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: color,
        shape: SadaShapes.expressiveSurface,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.xs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.xxs,
              children: [
                TweenAnimationBuilder<Color?>(
                  tween: ColorTween(end: onColor),
                  duration: SadaMotion.duration(context, SadaMotion.emphasized),
                  curve: SadaMotion.effectsCurve,
                  builder: (context, value, _) =>
                      Icon(icon, color: value ?? onColor),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AnimatedDefaultTextStyle(
                        duration: SadaMotion.duration(
                          context,
                          SadaMotion.emphasized,
                        ),
                        curve: SadaMotion.effectsCurve,
                        style: (context.text.bodySmall ?? const TextStyle())
                            .copyWith(
                              color: onColor,
                              fontFeatures: tabularNumbers
                                  ? const [FontFeature.tabularFigures()]
                                  : null,
                            ),
                        child: announce == null
                            ? Semantics(liveRegion: true, child: Text(message))
                            : Text(message),
                      ),
                      if (announce != null && announce.isNotEmpty)
                        Semantics(
                          liveRegion: true,
                          label: announce,
                          child: const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
                ...actions,
              ],
            ),
            if (footer != null) ...[const SizedBox(height: Space.xxs), footer],
          ],
        ),
      ),
    ),
  );
}

/// Immediate press feedback for the urgent Stay-live action: a small
/// interruptible scale that springs back on release/cancel. The button
/// keeps its own ripple, focus and semantics; Reduce Motion stays still.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child});
  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  void _set(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    return Listener(
      onPointerDown: (_) => _set(true),
      onPointerUp: (_) => _set(false),
      onPointerCancel: (_) => _set(false),
      child: AnimatedScale(
        scale: _pressed && !reduceMotion ? 0.96 : 1,
        duration: SadaMotion.duration(context, SadaMotion.fast),
        curve: _pressed ? SadaMotion.standardDecelerate : SadaMotion.spring,
        child: widget.child,
      ),
    );
  }
}
