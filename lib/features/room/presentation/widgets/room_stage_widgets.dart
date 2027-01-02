import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../models/live_room_models.dart';

/// Responsive speaker grid with live speaking indicator rings and moderation menu.
final class RoomStageGrid extends StatelessWidget {
  const RoomStageGrid({
    required this.snapshot,
    required this.activeSpeakerIds,
    required this.canModerate,
    required this.isHostViewer,
    required this.currentUserId,
    required this.onDemoteSpeaker,
    required this.onToggleHostMute,
    required this.onToggleModerator,
    required this.onTransferHost,
    required this.onKick,
    super.key,
  });

  final RoomSnapshot snapshot;
  final Set<String> activeSpeakerIds;
  final bool canModerate;
  final bool isHostViewer;
  final String? currentUserId;
  final ValueChanged<String> onDemoteSpeaker;
  final ValueChanged<String> onToggleHostMute;
  final ValueChanged<String> onToggleModerator;
  final ValueChanged<String> onTransferHost;
  final ValueChanged<String> onKick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('On stage', style: textTheme.titleMedium),
            const SizedBox(width: 8),
            Text(
              '${snapshot.speakers.length}/${snapshot.room.maxStageSeats}',
              style: textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (snapshot.microMicEnabled) ...[
              const SizedBox(width: 8),
              Chip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(Icons.timer_outlined, size: 14),
                label: const Text('Micro-Mic'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        if (snapshot.speakers.isEmpty)
          Card.outlined(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Text(
                  'Stage is open — tap Join stage below to speak.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 560 ? 4 : 3;
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: snapshot.speakers.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.86,
                ),
                itemBuilder: (context, index) {
                  final speaker = snapshot.speakers[index];
                  final isHost = speaker.userId == snapshot.room.hostId;
                  final isMod = snapshot.moderators.contains(speaker.userId);
                  final isHostMuted =
                      snapshot.hostMuted.contains(speaker.userId);
                  final isSpeaking =
                      activeSpeakerIds.contains(speaker.userId) && !isHostMuted;
                  final canModThis = canModerate &&
                      !isHost &&
                      speaker.userId != currentUserId;

                  return _SpeakerTile(
                    participant: speaker,
                    isHost: isHost,
                    isModerator: isMod,
                    isHostMuted: isHostMuted,
                    isSpeaking: isSpeaking,
                    canModerate: canModThis,
                    isHostViewer: isHostViewer && !isHost && speaker.userId != currentUserId,
                    onTap: () => context.push('/people/${speaker.userId}'),
                    onDemote: () => onDemoteSpeaker(speaker.userId),
                    onToggleMute: () => onToggleHostMute(speaker.userId),
                    onToggleModerator: () => onToggleModerator(speaker.userId),
                    onTransferHost: () => onTransferHost(speaker.userId),
                    onKick: () => onKick(speaker.userId),
                  );
                },
              );
            },
          ),
      ],
    );
  }
}

final class _SpeakerTile extends StatelessWidget {
  const _SpeakerTile({
    required this.participant,
    required this.isHost,
    required this.isModerator,
    required this.isHostMuted,
    required this.isSpeaking,
    required this.canModerate,
    required this.isHostViewer,
    required this.onTap,
    required this.onDemote,
    required this.onToggleMute,
    required this.onToggleModerator,
    required this.onTransferHost,
    required this.onKick,
  });

  final RoomParticipant participant;
  final bool isHost;
  final bool isModerator;
  final bool isHostMuted;
  final bool isSpeaking;
  final bool canModerate;
  final bool isHostViewer;
  final VoidCallback onTap;
  final VoidCallback onDemote;
  final VoidCallback onToggleMute;
  final VoidCallback onToggleModerator;
  final VoidCallback onTransferHost;
  final VoidCallback onKick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sada = context.sadaColors;
    final textTheme = Theme.of(context).textTheme;
    final initial =
        participant.label.isNotEmpty ? participant.label[0].toUpperCase() : '?';

    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      onLongPress: canModerate
          ? () {
              HapticFeedback.mediumImpact();
              _showModSheet(context);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                RepaintBoundary(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isSpeaking
                          ? sada.positive
                          : scheme.outlineVariant,
                      width: isSpeaking ? 3 : 1.5,
                    ),
                  ),
                  child: Opacity(
                    opacity: participant.isReconnecting ? 0.55 : 1.0,
                    child: CircleAvatar(
                      radius: 30,
                      backgroundColor: scheme.primaryContainer,
                      foregroundImage: participant.avatarUrl != null &&
                              participant.avatarUrl!.isNotEmpty
                          ? CachedNetworkImageProvider(participant.avatarUrl!)
                          : null,
                      onForegroundImageError: participant.avatarUrl != null &&
                              participant.avatarUrl!.isNotEmpty
                          ? (_, __) {}
                          : null,
                      child: Text(
                        initial,
                        style: textTheme.titleLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                  ),
                ),
                if (isHostMuted)
                  PositionedDirectional(
                    end: -2,
                    bottom: -2,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: scheme.errorContainer,
                      child: Icon(
                        Icons.mic_off,
                        size: 14,
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  )
                else if (isHost || isModerator)
                  PositionedDirectional(
                    end: -2,
                    bottom: -2,
                    child: CircleAvatar(
                      radius: 12,
                      backgroundColor: isHost
                          ? scheme.secondaryContainer
                          : scheme.tertiaryContainer,
                      child: Icon(
                        isHost ? Icons.star : Icons.shield_outlined,
                        size: 14,
                        color: isHost
                            ? scheme.onSecondaryContainer
                            : scheme.onTertiaryContainer,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              participant.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.labelLarge,
              textAlign: TextAlign.center,
            ),
            if (isHost || isModerator)
              Text(
                isHost ? 'Host' : 'Mod',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _showModSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text('View ${participant.label}'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onTap();
                },
              ),
              ListTile(
                leading: Icon(isHostMuted ? Icons.mic_none : Icons.mic_off_outlined),
                title: Text(isHostMuted ? 'Unmute speaker' : 'Mute speaker'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onToggleMute();
                },
              ),
              if (isHostViewer) ...[
                ListTile(
                  leading: Icon(
                    isModerator
                        ? Icons.remove_moderator_outlined
                        : Icons.shield_outlined,
                  ),
                  title: Text(
                    isModerator ? 'Remove moderator' : 'Make moderator',
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onToggleModerator();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.star_outline),
                  title: const Text('Transfer host'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    onTransferHost();
                  },
                ),
              ],
              ListTile(
                leading: const Icon(Icons.arrow_downward),
                title: const Text('Move to audience'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onDemote();
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.person_off_outlined,
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
                title: Text(
                  'Remove from room',
                  style: TextStyle(
                    color: Theme.of(sheetContext).colorScheme.error,
                  ),
                ),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  onKick();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Audience summary, hand-raise queue, stage invites, and cursor pagination.
final class RoomAudienceStrip extends StatelessWidget {
  const RoomAudienceStrip({
    required this.snapshot,
    required this.canModerate,
    required this.loadingMore,
    required this.onPromote,
    required this.onDismissHand,
    required this.onInvite,
    required this.onCancelInvite,
    required this.onLoadMore,
    super.key,
  });

  final RoomSnapshot snapshot;
  final bool canModerate;
  final bool loadingMore;
  final ValueChanged<String> onPromote;
  final ValueChanged<String> onDismissHand;
  final ValueChanged<String> onInvite;
  final ValueChanged<String> onCancelInvite;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    RoomParticipant? findAudience(String id) {
      for (final h in snapshot.handRaiseProfiles) {
        if (h.userId == id) return h;
      }
      for (final a in snapshot.audience) {
        if (a.userId == id) return a;
      }
      return null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (snapshot.handRaiseQueue.isNotEmpty) ...[
          Row(
            children: [
              Icon(Icons.front_hand_outlined, size: 18, color: scheme.secondary),
              const SizedBox(width: 6),
              Text(
                'Raised hands (${snapshot.handRaiseQueue.length})',
                style: textTheme.titleSmall,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Card.filled(
            color: scheme.surfaceContainerLow,
            child: Column(
              children: [
                for (final userId in snapshot.handRaiseQueue)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 16,
                      backgroundColor: scheme.secondaryContainer,
                      child: Text(
                        (findAudience(userId)?.label ?? 'M')[0].toUpperCase(),
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                    title: Text(
                      findAudience(userId)?.label ?? 'Listener',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: canModerate
                        ? Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Dismiss hand raise',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => onDismissHand(userId),
                              ),
                              FilledButton.tonal(
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  onPromote(userId);
                                },
                                child: const Text('Promote'),
                              ),
                            ],
                          )
                        : null,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Text('Audience', style: textTheme.titleMedium),
            const SizedBox(width: 8),
            Text(
              '${snapshot.audienceCount}',
              style: textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (snapshot.audience.isEmpty)
          Text(
            snapshot.audienceCount > 0
                ? '${snapshot.audienceCount} listening'
                : 'No listeners yet.',
            style: textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          )
        else ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final listener in snapshot.audience)
                ActionChip(
                  avatar: CircleAvatar(
                    backgroundColor:
                        snapshot.pendingInvites.contains(listener.userId)
                            ? scheme.secondaryContainer
                            : scheme.surfaceContainerHighest,
                    child: Text(
                      listener.label.isNotEmpty
                          ? listener.label[0].toUpperCase()
                          : '?',
                      style: textTheme.labelSmall,
                    ),
                  ),
                  label: Text(
                    snapshot.pendingInvites.contains(listener.userId)
                        ? '${listener.label} · Invited'
                        : listener.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: canModerate
                      ? () => _showListenerSheet(context, listener)
                      : () => context.push('/people/${listener.userId}'),
                ),
            ],
          ),
          if (snapshot.hasMoreAudience) ...[
            const SizedBox(height: 12),
            Center(
              child: OutlinedButton(
                onPressed: loadingMore ? null : onLoadMore,
                child: Text(loadingMore ? 'Loading…' : AppLocalizations.of(context).actionLoadMore),
              ),
            ),
          ],
        ],
      ],
    );
  }

  void _showListenerSheet(BuildContext context, RoomParticipant listener) {
    final invited = snapshot.pendingInvites.contains(listener.userId);
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text('View ${listener.label}'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                context.push('/people/${listener.userId}');
              },
            ),
            ListTile(
              leading: Icon(
                invited ? Icons.person_remove_outlined : Icons.mic_none_outlined,
              ),
              title: Text(invited ? 'Cancel stage invite' : 'Invite to stage'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                if (invited) {
                  onCancelInvite(listener.userId);
                } else {
                  onInvite(listener.userId);
                }
              },
            ),
          ],
        ),
      ),
    ),
    );
  }
}

