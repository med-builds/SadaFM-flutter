import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../rooms/data/rooms_api.dart';
import '../../../rooms/models/voice_room_models.dart';
import '../../data/livekit_room_engine.dart';
import '../providers/live_room_controller.dart';
import '../widgets/room_chat_sheet.dart';
import '../widgets/room_engagement_widgets.dart';
import '../widgets/room_stage_widgets.dart';

/// Full-screen M3 Expressive live voice room with speaker stage, audience queue,
/// live engagement (polls & activities), chat sheet, and thumb-zone toolbar.
/// System back / minimize pops the route while keeping LiveKit + mini-player alive.
final class LiveRoomScreen extends ConsumerStatefulWidget {
  const LiveRoomScreen({required this.roomId, super.key});

  final String roomId;

  @override
  ConsumerState<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

final class _LiveRoomScreenState extends ConsumerState<LiveRoomScreen> {
  bool _joining = false;
  String? _joinError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_ensureJoined());
    });
  }

  @override
  void didUpdateWidget(covariant LiveRoomScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.roomId != widget.roomId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_ensureJoined());
      });
    }
  }

  Future<void> _ensureJoined() async {
    final activeId = ref.read(activeRoomIdProvider);
    if (activeId == widget.roomId) {
      unawaited(ref.read(liveRoomControllerProvider.notifier).load(widget.roomId));
      return;
    }

    setState(() {
      _joining = true;
      _joinError = null;
    });
    try {
      final session = await ref.read(roomsApiProvider).joinRoom(widget.roomId);
      await ref.read(liveKitRoomEngineProvider.notifier).join(
            roomId: widget.roomId,
            roomTitle: session.roomTitle ?? 'Live room',
            livekitUrl: session.mediaUrl,
            token: session.mediaToken,
          );
      unawaited(
        ref.read(liveRoomControllerProvider.notifier).load(widget.roomId),
      );
      if (mounted) setState(() => _joining = false);
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't join this room.");
      setState(() {
        _joinError = failure.message;
        _joining = false;
      });
    }
  }

  Future<void> _runModAction(
    Future<void> Function() action,
    String fallback,
  ) async {
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, fallback);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      liveRoomControllerProvider.select((s) => s.closedByHostAbsence),
      (prev, next) {
        if (next && prev != true && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('This room closed because the host left.'),
            ),
          );
          ref.read(liveRoomControllerProvider.notifier).reset();
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/rooms');
          }
        }
      },
    );

    final roomState = ref.watch(liveRoomControllerProvider);
    final engineState = ref.watch(liveKitRoomEngineProvider);
    final currentUserId = ref.watch(authSessionProvider).userId;
    final title = roomState.snapshot?.room.title ??
        engineState.roomTitle ??
        'Live room';
    final snapshot = roomState.snapshot;
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);

    return PopScope(
      canPop: true,
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: l10n.roomMinimize,
            icon: const Icon(Icons.keyboard_arrow_down),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/rooms');
              }
            },
          ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
              if (engineState.reconnecting)
                Text(
                  'Reconnecting audio…',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.error,
                      ),
                )
              else if (snapshot != null &&
                  snapshot.room.targetLanguage.isNotEmpty)
                Text(
                  '${snapshot.room.targetLanguage.toUpperCase()} • '
                  '${snapshot.speakers.length + snapshot.audienceCount} in room',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
            ],
          ),
          actions: [
            if (roomState.canModerate) ...[
              IconButton(
                tooltip: snapshot?.microMicEnabled == true
                    ? 'Disable Micro-Mic'
                    : 'Enable Micro-Mic',
                icon: Icon(
                  snapshot?.microMicEnabled == true
                      ? Icons.timer
                      : Icons.timer_outlined,
                ),
                onPressed: () => unawaited(
                  _runModAction(
                    () => ref
                        .read(liveRoomControllerProvider.notifier)
                        .toggleMicroMic(),
                    "Couldn't toggle Micro-Mic.",
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Start an activity',
                icon: const Icon(Icons.auto_awesome_outlined),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
      useSafeArea: true,
                  isScrollControlled: true,
                  builder: (_) => const RoomActivityComposerSheet(),
                ),
              ),
              IconButton(
                tooltip: 'Start a poll',
                icon: const Icon(Icons.poll_outlined),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const RoomPollComposerSheet(),
                ),
              ),
            ],
          ],
        ),
        body: _joining
            ? const Center(child: CircularProgressIndicator())
            : _joinError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_joinError!, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.tonal(
                            onPressed: () => unawaited(_ensureJoined()),
                            child: Text(l10n.actionTryAgain),
                          ),
                        ],
                      ),
                    ),
                  )
                : Column(
                    children: [
                      Expanded(
                        child: Stack(
                          children: [
                            RefreshIndicator(
                              onRefresh: () => ref
                                  .read(liveRoomControllerProvider.notifier)
                                  .load(widget.roomId),
                              child: snapshot == null
                                  ? ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsets.all(24),
                                      children: [
                                        if (roomState.loading)
                                          const Center(
                                            child: CircularProgressIndicator(),
                                          )
                                        else if (roomState.error != null)
                                          Center(
                                            child: Text(
                                              roomState.error!,
                                              textAlign: TextAlign.center,
                                            ),
                                          ),
                                      ],
                                    )
                                  : ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsetsDirectional
                                          .fromSTEB(16, 12, 16, 32),
                                      children: [
                                        if (!roomState.isOnStage(currentUserId) &&
                                            roomState.isInvitedToStage(
                                              currentUserId,
                                            )) ...[
                                          Card.filled(
                                            color: scheme.secondaryContainer,
                                            child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  Text(
                                                    "You're invited to join the stage.",
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .titleSmall
                                                        ?.copyWith(
                                                          color: scheme
                                                              .onSecondaryContainer,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 8),
                                                  Wrap(
                                                    spacing: 8,
                                                    children: [
                                                      FilledButton(
                                                        onPressed: () =>
                                                            unawaited(
                                                          _runModAction(
                                                            () => ref
                                                                .read(
                                                                  liveRoomControllerProvider
                                                                      .notifier,
                                                                )
                                                                .acceptStageInvite(),
                                                            "Couldn't accept stage invite.",
                                                          ),
                                                        ),
                                                        child: Text(
                                                          l10n.actionAccept,
                                                        ),
                                                      ),
                                                      OutlinedButton(
                                                        onPressed: () =>
                                                            unawaited(
                                                          _runModAction(
                                                            () => ref
                                                                .read(
                                                                  liveRoomControllerProvider
                                                                      .notifier,
                                                                )
                                                                .declineStageInvite(),
                                                            "Couldn't decline stage invite.",
                                                          ),
                                                        ),
                                                        child: Text(
                                                          l10n.actionDecline,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                        ],
                                        if (snapshot.topic != null &&
                                            snapshot.topic!.isNotEmpty) ...[
                                          Card.filled(
                                            color: scheme.surfaceContainerLow,
                                            child: Padding(
                                              padding: const EdgeInsets.all(12),
                                              child: Row(
                                                children: [
                                                  Icon(
                                                    Icons.topic_outlined,
                                                    size: 18,
                                                    color: scheme.primary,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    child: Text(
                                                      snapshot.topic!,
                                                      style: Theme.of(context)
                                                          .textTheme
                                                          .bodyMedium,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                        ],
                                        RoomEngagementCard(state: roomState),
                                        RepaintBoundary(
                                          child: RoomStageGrid(
                                            snapshot: snapshot,
                                            activeSpeakerIds:
                                                engineState.activeSpeakerIds,
                                            canModerate: roomState.canModerate,
                                            isHostViewer: roomState.isHost,
                                            currentUserId: currentUserId,
                                            onDemoteSpeaker: (userId) =>
                                                unawaited(
                                              _runModAction(
                                                () => ref
                                                    .read(
                                                      liveRoomControllerProvider
                                                          .notifier,
                                                    )
                                                    .demoteSpeaker(userId),
                                                "Couldn't move speaker to audience.",
                                              ),
                                            ),
                                            onToggleHostMute: (userId) =>
                                                unawaited(
                                              _runModAction(
                                                () => ref
                                                    .read(
                                                      liveRoomControllerProvider
                                                          .notifier,
                                                    )
                                                    .toggleSpeakerHostMute(
                                                      userId,
                                                    ),
                                                "Couldn't update speaker mute.",
                                              ),
                                            ),
                                            onToggleModerator: (userId) =>
                                                unawaited(
                                              _runModAction(
                                                () => ref
                                                    .read(
                                                      liveRoomControllerProvider
                                                          .notifier,
                                                    )
                                                    .toggleModerator(userId),
                                                "Couldn't update moderator role.",
                                              ),
                                            ),
                                            onTransferHost: (userId) =>
                                                unawaited(
                                              _runModAction(
                                                () => ref
                                                    .read(
                                                      liveRoomControllerProvider
                                                          .notifier,
                                                    )
                                                    .transferHost(userId),
                                                "Couldn't transfer host role.",
                                              ),
                                            ),
                                            onKick: (userId) => unawaited(
                                              _runModAction(
                                                () => ref
                                                    .read(
                                                      liveRoomControllerProvider
                                                          .notifier,
                                                    )
                                                    .kickParticipant(userId),
                                                "Couldn't remove participant.",
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 20),
                                        RoomAudienceStrip(
                                          snapshot: snapshot,
                                          canModerate: roomState.canModerate,
                                          loadingMore:
                                              roomState.loadingMoreAudience,
                                          onDismissHand: (userId) => unawaited(
                                            _runModAction(
                                              () => ref
                                                  .read(
                                                    liveRoomControllerProvider
                                                        .notifier,
                                                  )
                                                  .dismissHandRaise(userId),
                                              "Couldn't dismiss raised hand.",
                                            ),
                                          ),
                                          onPromote: (userId) => unawaited(
                                            _runModAction(
                                              () => ref
                                                  .read(
                                                    liveRoomControllerProvider
                                                        .notifier,
                                                  )
                                                  .promoteSpeaker(userId),
                                              "Couldn't promote listener.",
                                            ),
                                          ),
                                          onInvite: (userId) => unawaited(
                                            _runModAction(
                                              () => ref
                                                  .read(
                                                    liveRoomControllerProvider
                                                        .notifier,
                                                  )
                                                  .inviteToStage(userId),
                                              "Couldn't invite listener to stage.",
                                            ),
                                          ),
                                          onCancelInvite: (userId) => unawaited(
                                            _runModAction(
                                              () => ref
                                                  .read(
                                                    liveRoomControllerProvider
                                                        .notifier,
                                                  )
                                                  .cancelStageInvite(userId),
                                              "Couldn't cancel stage invite.",
                                            ),
                                          ),
                                          onLoadMore: () => unawaited(
                                            ref
                                                .read(
                                                  liveRoomControllerProvider
                                                      .notifier,
                                                )
                                                .loadMoreAudience(),
                                          ),
                                        ),
                                      ],
                                    ),
                            ),
                            if (roomState.floatingReactions.isNotEmpty)
                              PositionedDirectional(
                                end: 16,
                                bottom: 12,
                                child: IgnorePointer(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      for (final pill
                                          in roomState.floatingReactions)
                                        Padding(
                                          padding:
                                              const EdgeInsetsDirectional.only(
                                            top: 6,
                                          ),
                                          child: Chip(
                                            visualDensity:
                                                VisualDensity.compact,
                                            label: Text(
                                              pill.senderLabel != null
                                                  ? '${pill.emoji} ${pill.senderLabel}'
                                                  : pill.emoji,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SafeArea(
                        top: false,
                        child: _RoomFloatingToolbar(roomId: widget.roomId),
                      ),
                    ],
                  ),
      ),
    );
  }
}

final class _RoomFloatingToolbar extends ConsumerStatefulWidget {
  const _RoomFloatingToolbar({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_RoomFloatingToolbar> createState() =>
      _RoomFloatingToolbarState();
}

final class _RoomFloatingToolbarState
    extends ConsumerState<_RoomFloatingToolbar> {
  bool _busy = false;

  Future<void> _runAction(Future<void> Function() action, String fallback) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, fallback);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOnStage = ref.watch(
      liveKitRoomEngineProvider.select((s) => s.isOnStage),
    );
    final isMuted = ref.watch(
      liveKitRoomEngineProvider.select((s) => s.isMuted),
    );
    final roomState = ref.watch(liveRoomControllerProvider);
    final myUserId = ref.watch(authSessionProvider).userId;
    final handRaised = roomState.isHandRaised(myUserId);
    final commentCount = roomState.snapshot?.comments.length ?? 0;
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final l10n = AppLocalizations.of(context);

    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              IconButton.filledTonal(
                tooltip: l10n.roomLeave,
                onPressed: _busy
                    ? null
                    : () => _runAction(() async {
                          HapticFeedback.mediumImpact();
                          try {
                            await ref
                                .read(roomsApiProvider)
                                .leaveRoom(widget.roomId);
                          } catch (error) {
                            // Never trap the user in local audio if offline.
                            debugPrint('live_room_screen.dart: $error');
                          } finally {
                            ref
                                .read(liveRoomControllerProvider.notifier)
                                .reset();
                            await ref
                                .read(liveKitRoomEngineProvider.notifier)
                                .leave();
                          }
                          if (mounted) {
                            if (context.canPop()) {
                              context.pop();
                            } else {
                              context.go('/rooms');
                            }
                          }
                        }, "Couldn't leave room."),
                style: IconButton.styleFrom(
                  backgroundColor: scheme.errorContainer,
                  foregroundColor: scheme.onErrorContainer,
                ),
                icon: const Icon(Icons.call_end_outlined),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: l10n.roomChat,
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
      useSafeArea: true,
                  isScrollControlled: true,
                  builder: (_) => const RoomChatSheet(),
                ),
                icon: Badge.count(
                  count: commentCount,
                  isLabelVisible: commentCount > 0,
                  child: const Icon(Icons.chat_bubble_outline),
                ),
              ),
              const SizedBox(width: 6),
              IconButton.filledTonal(
                tooltip: l10n.roomReact,
                icon: const Icon(Icons.add_reaction_outlined),
                onPressed: _busy ? null : () => _openReactionPicker(context),
              ),
              const SizedBox(width: 6),
              if (!isOnStage) ...[
                IconButton.filledTonal(
                  tooltip: handRaised ? l10n.roomLowerHand : l10n.roomRaiseHand,
                  style: handRaised
                      ? IconButton.styleFrom(
                          backgroundColor: scheme.secondaryContainer,
                          foregroundColor: scheme.onSecondaryContainer,
                        )
                      : null,
                  icon: Icon(
                    handRaised
                        ? Icons.front_hand
                        : Icons.front_hand_outlined,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            HapticFeedback.selectionClick();
                            await ref
                                .read(liveRoomControllerProvider.notifier)
                                .toggleHandRaise();
                          }, "Couldn't update hand raise."),
                ),
                const SizedBox(width: 6),
              ] else ...[
                IconButton.filledTonal(
                  tooltip: 'Step down to audience',
                  icon: const Icon(Icons.arrow_downward),
                  onPressed: _busy
                      ? null
                      : () => _runAction(() async {
                            HapticFeedback.lightImpact();
                            await ref
                                .read(liveRoomControllerProvider.notifier)
                                .leaveStage();
                          }, "Couldn't leave stage."),
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: !isOnStage
                    ? FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _runAction(() async {
                                  HapticFeedback.lightImpact();
                                  await ref
                                      .read(liveRoomControllerProvider.notifier)
                                      .claimStage();
                                }, "Couldn't join the stage."),
                        icon: const Icon(Icons.mic_none_outlined),
                        label: Text(
                          l10n.roomJoinStage,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      )
                    : FilledButton.icon(
                        onPressed: _busy
                            ? null
                            : () => _runAction(() async {
                                  HapticFeedback.lightImpact();
                                  await ref
                                      .read(liveRoomControllerProvider.notifier)
                                      .toggleMute();
                                }, "Couldn't toggle microphone."),
                        style: FilledButton.styleFrom(
                          backgroundColor: isMuted
                              ? scheme.surfaceContainerHighest
                              : sada.positive,
                          foregroundColor: isMuted
                              ? scheme.onSurfaceVariant
                              : sada.onPositive,
                        ),
                        icon: Icon(isMuted ? Icons.mic_off : Icons.mic),
                        label: Text(
                          isMuted ? l10n.roomMuted : l10n.roomSpeaking,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openReactionPicker(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 20, 28),
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final reaction in BackendReaction.values)
                  ActionChip(
                    label: Text('${reaction.emoji} ${reaction.label}'),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      unawaited(
                        _runAction(
                          () => ref
                              .read(liveRoomControllerProvider.notifier)
                              .sendReaction(reaction),
                          "Couldn't send reaction.",
                        ),
                      );
                      Navigator.of(sheetContext).pop();
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
