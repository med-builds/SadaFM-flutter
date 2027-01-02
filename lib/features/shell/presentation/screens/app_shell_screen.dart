import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../../dm/presentation/providers/dm_sync_controller.dart';
import '../../../room/data/livekit_room_engine.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../rooms/data/rooms_api.dart';

/// Persistent mobile shell with thumb-zone NavigationBar, unread Chats badge,
/// and interactive in-room mini-player.
final class AppShellScreen extends ConsumerWidget {
  const AppShellScreen({
    required this.navigationShell,
    required this.messagingEnabled,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final bool messagingEnabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeRoomId = ref.watch(activeRoomIdProvider);
    final unreadDms = ref.watch(
      dmSyncControllerProvider.select((s) => s.totalUnread),
    );

    final l10n = AppLocalizations.of(context);
    final destinations = <NavigationDestination>[
      NavigationDestination(
        icon: const Icon(Icons.graphic_eq_outlined),
        selectedIcon: const Icon(Icons.graphic_eq),
        label: l10n.navRooms,
      ),
      if (messagingEnabled)
        NavigationDestination(
          icon: Badge.count(
            count: unreadDms,
            isLabelVisible: unreadDms > 0,
            child: const Icon(Icons.chat_bubble_outline),
          ),
          selectedIcon: Badge.count(
            count: unreadDms,
            isLabelVisible: unreadDms > 0,
            child: const Icon(Icons.chat_bubble),
          ),
          label: l10n.navChats,
        ),
      NavigationDestination(
        icon: const Icon(Icons.people_outline),
        selectedIcon: const Icon(Icons.people),
        label: l10n.navPeople,
      ),
      NavigationDestination(
        icon: const Icon(Icons.notifications_none),
        selectedIcon: const Icon(Icons.notifications),
        label: l10n.navAlerts,
      ),
      NavigationDestination(
        icon: const Icon(Icons.person_outline),
        selectedIcon: const Icon(Icons.person),
        label: l10n.navProfile,
      ),
    ];

    return Scaffold(
      body: Column(
        children: [
          Expanded(child: navigationShell),
          if (activeRoomId != null) _InRoomMiniPlayer(roomId: activeRoomId),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          HapticFeedback.selectionClick();
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        destinations: destinations,
      ),
    );
  }
}

final class _InRoomMiniPlayer extends ConsumerStatefulWidget {
  const _InRoomMiniPlayer({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_InRoomMiniPlayer> createState() => _InRoomMiniPlayerState();
}

final class _InRoomMiniPlayerState extends ConsumerState<_InRoomMiniPlayer> {
  bool _leaving = false;

  Future<void> _leaveRoom() async {
    if (_leaving) return;
    HapticFeedback.mediumImpact();
    setState(() => _leaving = true);
    try {
      await ref.read(roomsApiProvider).leaveRoom(widget.roomId);
    } catch (_) {
      // Always disconnect local audio even when offline.
    } finally {
      await ref.read(liveKitRoomEngineProvider.notifier).leave();
      if (mounted) setState(() => _leaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.sadaColors;
    final title = ref.watch(
      liveKitRoomEngineProvider.select((s) => s.roomTitle ?? 'Live room'),
    );
    final isOnStage = ref.watch(
      liveKitRoomEngineProvider.select((s) => s.isOnStage),
    );
    final isMuted = ref.watch(
      liveKitRoomEngineProvider.select((s) => s.isMuted),
    );

    return Semantics(
      container: true,
      label: 'Active live room $title. Tap to open.',
      child: Material(
        color: colors.positiveContainer,
        child: InkWell(
          onTap: _leaving ? null : () => context.push('/room/${widget.roomId}'),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              children: [
                Icon(Icons.spatial_audio_off, color: colors.onPositiveContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          color: colors.onPositiveContainer,
                        ),
                  ),
                ),
                if (isOnStage)
                  IconButton(
                    tooltip: isMuted ? 'Unmute' : 'Mute',
                    icon: Icon(
                      isMuted ? Icons.mic_off : Icons.mic,
                      color: colors.onPositiveContainer,
                    ),
                    onPressed: _leaving
                        ? null
                        : () {
                            HapticFeedback.lightImpact();
                            unawaited(
                              ref
                                  .read(liveKitRoomEngineProvider.notifier)
                                  .setMuted(!isMuted),
                            );
                          },
                  ),
                IconButton(
                  tooltip: 'Leave room',
                  icon: _leaving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colors.onPositiveContainer,
                          ),
                        )
                      : Icon(Icons.close, color: colors.onPositiveContainer),
                  onPressed: _leaving ? null : _leaveRoom,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
