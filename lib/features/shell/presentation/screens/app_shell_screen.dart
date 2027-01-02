import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/routing/app_router.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../dm/presentation/providers/dm_sync_controller.dart';
import '../../../notifications/data/notifications_api.dart';
import '../../../people/data/users_api.dart';
import '../../../room/data/livekit_room_engine.dart';
import '../../../rooms/data/rooms_api.dart';
import '../../../rooms/presentation/widgets/start_room_sheet.dart';

/// Persistent mobile shell matching SadaFM's floating pill navigation bar
/// with a detached `+` quick-start button and floating in-room mini-player.
final class AppShellScreen extends ConsumerWidget {
  const AppShellScreen({
    required this.navigationShell,
    required this.messagingEnabled,
    super.key,
  });

  final StatefulNavigationShell navigationShell;
  final bool messagingEnabled;

  Future<void> _openStartRoom(BuildContext context) async {
    HapticFeedback.lightImpact();
    final createdId = await showStartRoomSheet(context);
    if (createdId != null && context.mounted) {
      context.push('/room/$createdId');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final activeRoomId = ref.watch(activeRoomIdProvider);
    final unreadDms = ref.watch(
      dmSyncControllerProvider.select((s) => s.totalUnread),
    );
    final unreadAlerts = ref.watch(
      notificationsInboxProvider.select(
        (async) => async.value?.where((n) => !n.read).length ?? 0,
      ),
    );
    final myProfile = ref.watch(myProfileProvider).value;
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    final items = <_NavItemData>[
      _NavItemData(
        icon: Icons.graphic_eq_outlined,
        selectedIcon: Icons.graphic_eq,
        label: l10n.navRooms,
      ),
      if (messagingEnabled)
        _NavItemData(
          icon: Icons.chat_bubble_outline,
          selectedIcon: Icons.chat_bubble,
          label: l10n.navChats,
          badgeCount: unreadDms,
        ),
      _NavItemData(
        icon: Icons.people_outline,
        selectedIcon: Icons.people,
        label: l10n.navPeople,
      ),
      _NavItemData(
        icon: Icons.notifications_none,
        selectedIcon: Icons.notifications,
        label: l10n.navAlerts,
        badgeCount: unreadAlerts,
      ),
      _NavItemData(
        icon: Icons.person_outline,
        selectedIcon: Icons.person,
        label: l10n.navProfile,
        avatarUrl: myProfile?.avatarUrl,
        avatarInitial: (myProfile?.label.isNotEmpty ?? false)
            ? myProfile!.label.substring(0, 1).toUpperCase()
            : null,
      ),
    ];

    final currentIndex = navigationShell.currentIndex;

    return Scaffold(
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (activeRoomId != null) ...[
              _InRoomMiniPlayer(roomId: activeRoomId),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: scheme.brightness == Brightness.light
                        ? scheme.surfaceContainerLowest
                        : scheme.surfaceContainerHigh,
                    elevation: 6,
                    shadowColor: scheme.shadow.withValues(alpha: 0.14),
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < items.length; i++)
                            i == currentIndex
                                ? Flexible(
                                    child: _FloatingNavItem(
                                      data: items[i],
                                      selected: true,
                                      onTap: () {
                                        HapticFeedback.selectionClick();
                                        navigationShell.goBranch(
                                          i,
                                          initialLocation: true,
                                        );
                                      },
                                    ),
                                  )
                                : _FloatingNavItem(
                                    data: items[i],
                                    selected: false,
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      navigationShell.goBranch(
                                        i,
                                        initialLocation: false,
                                      );
                                    },
                                  ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Material(
                  color: scheme.primary,
                  elevation: 6,
                  shadowColor: scheme.shadow.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openStartRoom(context),
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: Icon(
                        Icons.add,
                        color: scheme.onPrimary,
                        size: 28,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class _NavItemData {
  const _NavItemData({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.badgeCount = 0,
    this.avatarUrl,
    this.avatarInitial,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badgeCount;
  final String? avatarUrl;
  final String? avatarInitial;
}

final class _FloatingNavItem extends StatelessWidget {
  const _FloatingNavItem({
    required this.data,
    required this.selected,
    required this.onTap,
  });

  final _NavItemData data;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final hasAvatar =
        data.avatarUrl != null && data.avatarUrl!.startsWith('https://');

    Widget iconWidget;
    if (hasAvatar || data.avatarInitial != null) {
      iconWidget = Container(
        padding: selected ? const EdgeInsets.all(2) : EdgeInsets.zero,
        decoration: selected
            ? BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.onPrimaryContainer, width: 1.5),
              )
            : null,
        child: CircleAvatar(
          radius: 12,
          backgroundColor: scheme.secondaryContainer,
          foregroundColor: scheme.onSecondaryContainer,
          foregroundImage: hasAvatar ? CachedNetworkImageProvider(data.avatarUrl!) : null,
          onForegroundImageError: hasAvatar
              ? (error, stackTrace) {
                  debugPrint('Nav avatar load failed: $error');
                }
              : null,
          child: Text(
            data.avatarInitial ?? '?',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
          ),
        ),
      );
    } else {
      final rawIcon = Icon(
        selected ? data.selectedIcon : data.icon,
        size: 22,
        color: selected ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
      );
      iconWidget = data.badgeCount > 0
          ? Badge.count(
              count: data.badgeCount,
              backgroundColor: scheme.error,
              textColor: scheme.onError,
              child: rawIcon,
            )
          : rawIcon;
    }

    return Semantics(
      button: true,
      selected: selected,
      label: data.label,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected ? scheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40, minHeight: 48),
            child: Padding(
              padding: EdgeInsetsDirectional.symmetric(
                horizontal: selected ? 12 : 8,
                vertical: 8,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  iconWidget,
                  if (selected) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        data.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.labelLarge?.copyWith(
                          color: scheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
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
    } catch (e) {
      debugPrint('Mini-player leaveRoom error: $e');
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
        elevation: 4,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _leaving ? null : () => context.push('/room/${widget.roomId}'),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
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
