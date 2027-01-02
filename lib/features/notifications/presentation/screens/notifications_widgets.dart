part of 'notifications_screen.dart';

sealed class _AlertEntry {
  const _AlertEntry();
}

final class _AlertSingleEntry extends _AlertEntry {
  const _AlertSingleEntry(this.item);
  final NotificationItem item;
}

final class _AlertGroupEntry extends _AlertEntry {
  const _AlertGroupEntry({required this.groupKey, required this.items});
  final String groupKey;
  final List<NotificationItem> items;
}

final class _AlertSection {
  const _AlertSection({required this.label, required this.entries});
  final String label;
  final List<_AlertEntry> entries;
}

final class _GroupedAlertCard extends StatelessWidget {
  const _GroupedAlertCard({
    required this.group,
    required this.expanded,
    required this.relativeTime,
    required this.onToggle,
    required this.onTapItem,
    required this.onMoreItem,
  });

  final _AlertGroupEntry group;
  final bool expanded;
  final String Function(String iso) relativeTime;
  final VoidCallback onToggle;
  final ValueChanged<NotificationItem> onTapItem;
  final ValueChanged<NotificationItem> onMoreItem;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final first = group.items.first;
    final actorLabel = first.actorName ?? 'Someone';
    final initial =
        actorLabel.isNotEmpty ? actorLabel.substring(0, 1).toUpperCase() : 'S';
    final hasUnread = group.items.any((n) => !n.read);

    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(22),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 10, 14),
              child: Row(
                children: [
                  _AlertAvatarWithBadge(
                    initial: initial,
                    badgeColor: scheme.primaryContainer,
                    badgeIconColor: scheme.onPrimaryContainer,
                    borderColor: scheme.surfaceContainerLow,
                    icon: Icons.graphic_eq,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$actorLabel started ${group.items.length} rooms',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          relativeTime(first.createdAt),
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (hasUnread) ...[
                    Icon(
                      Icons.circle,
                      size: 9,
                      color: scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                  ],
                  IconButton(
                    tooltip: expanded ? 'Collapse alerts' : 'Expand alerts',
                    icon: Icon(
                      expanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      color: scheme.onSurfaceVariant,
                    ),
                    onPressed: onToggle,
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 10, 10),
              child: Column(
                children: [
                  for (var i = 0; i < group.items.length; i++) ...[
                    if (i > 0) const SizedBox(height: 6),
                    _GroupedSubAlertTile(
                      item: group.items[i],
                      timestamp: relativeTime(group.items[i].createdAt),
                      onTap: () => onTapItem(group.items[i]),
                      onMore: () => onMoreItem(group.items[i]),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

final class _GroupedSubAlertTile extends StatelessWidget {
  const _GroupedSubAlertTile({
    required this.item,
    required this.timestamp,
    required this.onTap,
    required this.onMore,
  });

  final NotificationItem item;
  final String timestamp;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onMore,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 14, 12),
          child: Row(
            children: [
              Icon(
                Icons.graphic_eq,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.body?.isNotEmpty == true
                          ? item.body!
                          : (item.title ?? 'Live room'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface,
                      ),
                    ),
                    if (timestamp.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        timestamp,
                        style: text.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (!item.read) ...[
                Icon(
                  Icons.circle,
                  size: 9,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 2),
              ],

            ],
          ),
        ),
      ),
    );
  }
}

final class _SingleAlertCard extends StatelessWidget {
  const _SingleAlertCard({
    required this.item,
    required this.isRoom,
    required this.icon,
    required this.timestamp,
    required this.onTap,
    required this.onMore,
  });

  final NotificationItem item;
  final bool isRoom;
  final IconData icon;
  final String timestamp;
  final VoidCallback onTap;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final actorLabel = item.actorName ?? 'S';
    final initial =
        actorLabel.isNotEmpty ? actorLabel.substring(0, 1).toUpperCase() : 'S';
    final bgColor =
        item.read ? scheme.surfaceContainerLow : scheme.surfaceContainer;

    return Semantics(
      button: true,
      label: '${item.title ?? item.type}, ${item.read ? 'read' : 'unread'}',
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMore,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
            child: Row(
              children: [
                _AlertAvatarWithBadge(
                  initial: initial,
                  badgeColor: isRoom
                      ? scheme.tertiaryContainer
                      : scheme.primaryContainer,
                  badgeIconColor: isRoom
                      ? scheme.onTertiaryContainer
                      : scheme.onPrimaryContainer,
                  borderColor: bgColor,
                  icon: icon,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        item.title ?? item.actorName ?? 'Activity',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleSmall?.copyWith(
                          fontWeight:
                              item.read ? FontWeight.w500 : FontWeight.w600,
                          color: scheme.onSurface,
                        ),
                      ),
                      if (item.body != null && item.body!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          item.body!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (timestamp.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          timestamp,
                          style: text.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (!item.read) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.circle,
                    size: 9,
                    color: scheme.onSurfaceVariant,
                  ),
                ],

              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _AlertAvatarWithBadge extends StatelessWidget {
  const _AlertAvatarWithBadge({
    required this.initial,
    required this.badgeColor,
    required this.badgeIconColor,
    required this.borderColor,
    required this.icon,
  });

  final String initial;
  final Color badgeColor;
  final Color badgeIconColor;
  final Color borderColor;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: scheme.secondaryContainer,
            foregroundColor: scheme.onSecondaryContainer,
            child: Text(
              initial,
              style: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          PositionedDirectional(
            end: -2,
            bottom: -2,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: badgeColor,
                shape: BoxShape.circle,
                border: Border.all(color: borderColor, width: 2),
              ),
              child: Icon(icon, size: 12, color: badgeIconColor),
            ),
          ),
        ],
      ),
    );
  }
}

final class _AlertSegmentTab extends StatelessWidget {
  const _AlertSegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Expanded(
      child: Material(
        color: selected ? scheme.tertiaryContainer : Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Center(
              child: Padding(
                padding: const EdgeInsetsDirectional.symmetric(
                  vertical: 8,
                  horizontal: 4,
                ),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge?.copyWith(
                    color: selected
                        ? scheme.onTertiaryContainer
                        : scheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _EmptyAlertsCard extends StatelessWidget {
  const _EmptyAlertsCard({
    required this.filter,
    required this.onFindPeople,
  });

  final _AlertFilter filter;
  final VoidCallback onFindPeople;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final (icon, title, subtitle) = switch (filter) {
      _AlertFilter.social => (
          Icons.group,
          'No social alerts',
          'Replies, mentions and new followers will appear here.',
        ),
      _AlertFilter.rooms => (
          Icons.graphic_eq,
          'No room alerts',
          'Invites and hosts going live will appear here.',
        ),
      _AlertFilter.unread => (
          Icons.done_all,
          'All caught up',
          'You have no unread alerts right now.',
        ),
      _AlertFilter.all => (
          Icons.notifications_none,
          'No alerts yet',
          'Room invites, replies and new followers will appear here.',
        ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(24, 24, 24, 24),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, size: 26, color: scheme.onPrimaryContainer),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (filter == _AlertFilter.social || filter == _AlertFilter.all) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: onFindPeople,
              style: FilledButton.styleFrom(
                backgroundColor: scheme.primaryContainer,
                foregroundColor: scheme.onPrimaryContainer,
                shape: const StadiumBorder(),
                minimumSize: const Size(0, 48),
                padding: const EdgeInsetsDirectional.symmetric(horizontal: 22),
              ),
              child: const Text('Find people'),
            ),
          ],
        ],
      ),
    );
  }
}
