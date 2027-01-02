import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/notifications_api.dart';

part 'notifications_widgets.dart';

enum _AlertFilter { all, unread, rooms, social }

/// Web-styled Alerts screen with 4-segment lavender pill track, date headers
/// (`Today` / `Yesterday`), collapsible same-actor room groups, and native
/// M3 bottom sheets for alert actions.
final class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

final class _NotificationsScreenState
    extends ConsumerState<NotificationsScreen> {
  _AlertFilter _filter = _AlertFilter.all;
  final Set<String> _expandedGroupKeys = <String>{};
  List<NotificationItem>? _cachedAllItems;
  _AlertFilter? _cachedFilter;
  List<_AlertSection> _cachedSections = const [];

  List<_AlertSection> _getSections(List<NotificationItem> allItems) {
    if (identical(_cachedAllItems, allItems) && _cachedFilter == _filter) {
      return _cachedSections;
    }
    final filtered = _applyFilter(allItems);
    final sections = _buildSections(filtered);
    _cachedAllItems = allItems;
    _cachedFilter = _filter;
    _cachedSections = sections;
    return sections;
  }

  bool _isRoomType(String type) =>
      type == 'HOST_WENT_LIVE' || type == 'ROOM_DIRECT_INVITE';

  bool _isSocialType(String type) =>
      type == 'NEW_FOLLOWER' ||
      type == 'COMMENT_MENTION' ||
      type == 'COMMENT_REPLY';

  List<NotificationItem> _applyFilter(List<NotificationItem> items) {
    return switch (_filter) {
      _AlertFilter.all => items,
      _AlertFilter.unread => items.where((n) => !n.read).toList(),
      _AlertFilter.rooms => items.where((n) => _isRoomType(n.type)).toList(),
      _AlertFilter.social => items.where((n) => _isSocialType(n.type)).toList(),
    };
  }

  Future<void> _markAllRead(List<NotificationItem> items) async {
    final unreadIds = items.where((n) => !n.read).map((n) => n.id).toList();
    if (unreadIds.isEmpty) return;
    await ref.read(notificationsInboxProvider.notifier).markAllRead(unreadIds);
  }

  Future<void> _openAlertItemActions(NotificationItem item) async {
    HapticFeedback.selectionClick();
    final notifier = ref.read(notificationsInboxProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!item.read)
              ListTile(
                leading: const Icon(Icons.done),
                title: const Text('Mark as read'),
                onTap: () {
                  Navigator.of(sheetCtx).pop();
                  unawaited(notifier.markRead(item.id));
                },
              ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: scheme.error),
              title: Text(
                'Delete alert',
                style: TextStyle(color: scheme.error),
              ),
              onTap: () {
                Navigator.of(sheetCtx).pop();
                unawaited(notifier.deleteOne(item.id));
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  String _dayBucketLabel(String isoTimestamp) {
    final parsed = DateTime.tryParse(isoTimestamp)?.toLocal();
    if (parsed == null) return 'Earlier';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final itemDay = DateTime(parsed.year, parsed.month, parsed.day);
    final diff = today.difference(itemDay).inDays;
    if (diff <= 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return '${parsed.day}/${parsed.month}/${parsed.year}';
  }

  String _relativeTime(String isoTimestamp) {
    final parsed = DateTime.tryParse(isoTimestamp)?.toLocal();
    if (parsed == null) return '';
    final diff = DateTime.now().difference(parsed);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
    if (diff.inHours == 1) return '1 hour ago';
    if (diff.inHours < 24) return '${diff.inHours} hours ago';
    if (diff.inDays == 1) return '1 day ago';
    return '${diff.inDays} days ago';
  }

  List<_AlertSection> _buildSections(List<NotificationItem> items) {
    final byDay = <String, List<NotificationItem>>{};
    for (final item in items) {
      final bucket = _dayBucketLabel(item.createdAt);
      byDay.putIfAbsent(bucket, () => <NotificationItem>[]).add(item);
    }

    final sections = <_AlertSection>[];
    for (final entry in byDay.entries) {
      final dayLabel = entry.key;
      final dayItems = entry.value;
      final entries = <_AlertEntry>[];

      // Group same-actor HOST_WENT_LIVE alerts within the same day bucket.
      final groupedRoomByActor = <String, List<NotificationItem>>{};
      for (final item in dayItems) {
        if (item.type == 'HOST_WENT_LIVE' && item.actorId.isNotEmpty) {
          groupedRoomByActor
              .putIfAbsent(item.actorId, () => <NotificationItem>[])
              .add(item);
        }
      }

      final emittedActors = <String>{};
      for (final item in dayItems) {
        if (item.type == 'HOST_WENT_LIVE' && item.actorId.isNotEmpty) {
          final actorGroup = groupedRoomByActor[item.actorId]!;
          if (actorGroup.length >= 2) {
            if (emittedActors.add(item.actorId)) {
              entries.add(
                _AlertGroupEntry(
                  groupKey: '$dayLabel::${item.actorId}',
                  items: actorGroup,
                ),
              );
            }
            continue;
          }
        }
        entries.add(_AlertSingleEntry(item));
      }

      sections.add(_AlertSection(label: dayLabel, entries: entries));
    }
    return sections;
  }

  Future<void> _openNotificationAndMarkRead(NotificationItem item) async {
    HapticFeedback.selectionClick();
    if (!item.read) {
      try {
        await ref.read(notificationsInboxProvider.notifier).markRead(item.id);
      } catch (e) {
        debugPrint('Mark notification read failed: $e');
      }
    }
    if (!mounted) return;
    _openTarget(context, item);
  }

  @override
  Widget build(BuildContext context) {
    final inboxAsync = ref.watch(notificationsInboxProvider);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final allItems = inboxAsync.value ?? const <NotificationItem>[];
    final unreadCount = allItems.where((n) => !n.read).length;
    final sections = _getSections(allItems);
    final visibleEmpty = sections.isEmpty;

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () =>
              ref.read(notificationsInboxProvider.notifier).refresh(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Header: "Alerts" + overflow menu
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 8, 8),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          AppLocalizations.of(context).navAlerts,
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Alerts options',
                        icon: Icon(
                          Icons.more_vert,
                          color: scheme.onSurfaceVariant,
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          unawaited(
                            showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              useSafeArea: true,
                              builder: (sheetCtx) => SafeArea(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ListTile(
                                      leading: const Icon(Icons.done_all),
                                      title: const Text('Mark all as read'),
                                      onTap: () {
                                        Navigator.of(sheetCtx).pop();
                                        unawaited(_markAllRead(allItems));
                                      },
                                    ),
                                    ListTile(
                                      leading: const Icon(
                                        Icons.notifications_outlined,
                                      ),
                                      title:
                                          const Text('Notification settings'),
                                      onTap: () {
                                        Navigator.of(sheetCtx).pop();
                                        context.push(
                                          '/profile/account/notifications',
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // 4-segment lavender pill track
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Container(
                    padding: const EdgeInsetsDirectional.all(4),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        _AlertSegmentTab(
                          label: 'All',
                          selected: _filter == _AlertFilter.all,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _filter = _AlertFilter.all);
                          },
                        ),
                        _AlertSegmentTab(
                          label: unreadCount > 0
                              ? 'Unread · $unreadCount'
                              : 'Unread',
                          selected: _filter == _AlertFilter.unread,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _filter = _AlertFilter.unread);
                          },
                        ),
                        _AlertSegmentTab(
                          label: 'Rooms',
                          selected: _filter == _AlertFilter.rooms,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _filter = _AlertFilter.rooms);
                          },
                        ),
                        _AlertSegmentTab(
                          label: 'Social',
                          selected: _filter == _AlertFilter.social,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setState(() => _filter = _AlertFilter.social);
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              inboxAsync.when(
                loading: () => const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) {
                  final failure =
                      describeHttpFailure(error, "Couldn't load alerts.");
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding:
                          const EdgeInsetsDirectional.fromSTEB(16, 40, 16, 24),
                      child: Column(
                        children: [
                          Text(
                            failure.message,
                            textAlign: TextAlign.center,
                            style: text.bodyLarge?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.tonal(
                            onPressed: () => unawaited(
                              ref
                                  .read(notificationsInboxProvider.notifier)
                                  .refresh(),
                            ),
                            child: Text(
                              AppLocalizations.of(context).actionTryAgain,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
                data: (_) {
                  if (visibleEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          4,
                          16,
                          112,
                        ),
                        child: _EmptyAlertsCard(
                          filter: _filter,
                          onFindPeople: () => context.go('/people'),
                        ),
                      ),
                    );
                  }
                  return SliverPadding(
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 112),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, sIdx) {
                          final section = sections[sIdx];
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: EdgeInsetsDirectional.fromSTEB(
                                  4,
                                  sIdx == 0 ? 4 : 18,
                                  4,
                                  8,
                                ),
                                child: Text(
                                  section.label,
                                  style: text.labelLarge?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              for (var eIdx = 0;
                                  eIdx < section.entries.length;
                                  eIdx++) ...[
                                if (eIdx > 0) const SizedBox(height: 10),
                                switch (section.entries[eIdx]) {
                                  final _AlertGroupEntry group =>
                                    _GroupedAlertCard(
                                      group: group,
                                      expanded: _expandedGroupKeys
                                          .contains(group.groupKey),
                                      relativeTime: _relativeTime,
                                      onToggle: () {
                                        HapticFeedback.selectionClick();
                                        setState(() {
                                          if (_expandedGroupKeys
                                              .contains(group.groupKey)) {
                                            _expandedGroupKeys
                                                .remove(group.groupKey);
                                          } else {
                                            _expandedGroupKeys
                                                .add(group.groupKey);
                                          }
                                        });
                                      },
                                      onTapItem: (item) => unawaited(
                                        _openNotificationAndMarkRead(item),
                                      ),
                                      onMoreItem: (item) => unawaited(
                                        _openAlertItemActions(item),
                                      ),
                                    ),
                                  final _AlertSingleEntry single =>
                                    _SingleAlertCard(
                                      item: single.item,
                                      isRoom: _isRoomType(single.item.type),
                                      icon: _iconFor(single.item.type),
                                      timestamp: _relativeTime(
                                        single.item.createdAt,
                                      ),
                                      onTap: () => unawaited(
                                        _openNotificationAndMarkRead(
                                          single.item,
                                        ),
                                      ),
                                      onMore: () => unawaited(
                                        _openAlertItemActions(single.item),
                                      ),
                                    ),
                                },
                              ],
                            ],
                          );
                        },
                        childCount: sections.length,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  IconData _iconFor(String type) => switch (type) {
        'HOST_WENT_LIVE' || 'ROOM_DIRECT_INVITE' => Icons.graphic_eq,
        'COMMENT_MENTION' || 'COMMENT_REPLY' => Icons.chat_bubble_outline,
        'NEW_FOLLOWER' => Icons.person_add_alt_1_outlined,
        _ => Icons.notifications_none,
      };

  void _openTarget(BuildContext context, NotificationItem item) {
    final refId = item.referenceId;
    switch (item.type) {
      case 'HOST_WENT_LIVE' ||
            'ROOM_DIRECT_INVITE' ||
            'COMMENT_MENTION' ||
            'COMMENT_REPLY'
          when refId != null && refId.isNotEmpty:
        context.push('/room/$refId');
      case 'NEW_FOLLOWER' when item.actorId.isNotEmpty:
        context.push('/people/${item.actorId}');
      default:
        break;
    }
  }
}

