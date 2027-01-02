import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/context_menu.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/swipe_action_reveal.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/notifications/data/notifications_api.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/alert_presentation.dart';
import 'package:sadafm_mobile/features/notifications/presentation/widgets/live_alert_row.dart';
import 'package:sadafm_mobile/features/notifications/presentation/widgets/alerts_inbox.dart';
import 'package:sadafm_mobile/features/notifications/presentation/widgets/list_skeleton.dart';

typedef AlertSwipe = ({String id, SwipeRevealSide side});

class LiveAlertsView extends StatelessWidget {
  const LiveAlertsView({
    required this.items,
    required this.imageOrigin,
    required this.filter,
    required this.unreadCount,
    required this.busy,
    required this.isLoading,
    required this.isLoadingMore,
    required this.error,
    required this.streamError,
    required this.moreError,
    required this.nextCursor,
    required this.onSetFilter,
    required this.onOpen,
    required this.actionFor,
    required this.roomStatusFor,
    required this.relationshipBusyIds,
    required this.onFollowBack,
    required this.onUnfollow,
    required this.onToggleLiveAlerts,
    required this.onOpenProfile,
    required this.onMarkRead,
    required this.onMarkAllRead,
    required this.onRemove,
    required this.onClearHistory,
    required this.onOpenSettings,
    required this.onRetry,
    required this.onRetryStream,
    required this.onLoadMore,
    required this.onEmptyAction,
    this.viewerId,
    this.onRefresh,
    this.onMessage,
    this.messageBusy = false,
    this.busyIds = const {},
    this.messageBusyId,
    this.revealedAlert,
    this.onSwipeChanged,
    super.key,
  });

  final List<InboxItem> items;
  final Uri imageOrigin;
  final NotificationFilter filter;
  final int? unreadCount;
  final bool busy;
  final bool isLoading;
  final bool isLoadingMore;
  final Object? error;
  final Object? streamError;
  final Object? moreError;
  final InboxCursor? nextCursor;
  final ValueChanged<NotificationFilter> onSetFilter;
  final ValueChanged<InboxItem> onOpen;
  final AlertAction Function(InboxItem) actionFor;
  final AlertRoomStatus Function(InboxItem) roomStatusFor;
  final Set<String> relationshipBusyIds;
  final ValueChanged<InboxItem> onFollowBack, onUnfollow;
  final void Function(InboxItem, bool) onToggleLiveAlerts;
  final ValueChanged<InboxItem> onOpenProfile;
  final ValueChanged<InboxItem> onMarkRead;
  final VoidCallback? onMarkAllRead;
  final ValueChanged<InboxItem> onRemove;
  final VoidCallback onClearHistory;
  final VoidCallback onOpenSettings;
  final VoidCallback onRetry;
  final VoidCallback onRetryStream;
  final VoidCallback onLoadMore;
  final VoidCallback onEmptyAction;
  final AlertSwipe? revealedAlert;
  final String? viewerId;
  final bool messageBusy;

  /// Per-item busy state: one alert updating must not freeze the list.
  /// [busy] remains for whole-inbox operations (mark all, clear).
  final Set<String> busyIds;
  final String? messageBusyId;
  final Future<void> Function()? onRefresh;
  final ValueChanged<InboxItem>? onMessage;
  final void Function(String id, SwipeRevealSide? side)? onSwipeChanged;

  List<InboxItem> get _filteredItems =>
      items.where((item) => matchesAlertFilter(item, filter)).toList();

  @override
  Widget build(BuildContext context) {
    final visibleItems = _filteredItems;
    final canClear =
        visibleItems.isNotEmpty ||
        nextCursor != null ||
        ((filter == NotificationFilter.all ||
                filter == NotificationFilter.unread) &&
            (unreadCount ?? 0) > 0);
    final entries = _entries(visibleItems);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.l.alerts),
        actionsPadding: const EdgeInsetsDirectional.only(end: Space.md),
        actions: [
          if ((unreadCount ?? 0) > 0 && onMarkAllRead != null)
            // Label + count where it fits; icon + count badge (same
            // tooltip/semantics) on narrow screens or large text.
            if (MediaQuery.sizeOf(context).width >= 420 &&
                !SadaLayout.stacksForLargeText(context, at: 14))
              FilledButton.tonalIcon(
                key: const ValueKey('alerts-mark-all-read'),
                icon: const Icon(Icons.done_all),
                style: FilledButton.styleFrom(
                  backgroundColor: context.colors.primaryContainer,
                  foregroundColor: context.colors.onPrimaryContainer,
                  minimumSize: const Size(48, 48),
                ),
                onPressed: busy ? null : onMarkAllRead,
                label: Text(context.l.alertMarkAllReadCount(unreadCount!)),
              )
            else
              IconButton.filledTonal(
                key: const ValueKey('alerts-mark-all-read'),
                tooltip: context.l.alertMarkAllReadCount(unreadCount!),
                icon: Badge.count(
                  count: unreadCount!,
                  maxCount: 99,
                  child: const Icon(Icons.done_all),
                ),
                style: IconButton.styleFrom(
                  backgroundColor: context.colors.primaryContainer,
                  foregroundColor: context.colors.onPrimaryContainer,
                ),
                onPressed: busy ? null : onMarkAllRead,
              ),
          SadaContextMenu(
            icon: Icons.more_vert,
            enabled: !busy,
            items: [
              SadaMenuAction(
                icon: Icons.settings_outlined,
                label: context.l.notificationSettings,
                onPressed: onOpenSettings,
              ),
              if (canClear)
                SadaMenuAction(
                  icon: Icons.delete_sweep_outlined,
                  label: filter == NotificationFilter.all
                      ? context.l.clearHistory
                      : context.l.alertClearCategory(
                          alertFilterLabel(context, filter),
                        ),
                  onPressed: onClearHistory,
                  destructive: true,
                ),
            ],
          ),
        ],
      ),
      body: AlertsInbox.builder(
        options: {
          for (final value in NotificationFilter.values)
            value: alertFilterLabel(context, value),
        },
        onRefresh: onRefresh,
        value: filter,
        onChanged: busy ? null : onSetFilter,
        // Row widgets build lazily as they scroll into view; only the
        // lightweight builder closures are created up front.
        itemCount: entries.length,
        itemBuilder: (context, index) => entries[index](context),
      ),
    );
  }

  List<Widget Function(BuildContext)> _entries(List<InboxItem> visibleItems) =>
      [
        if (streamError != null)
          (context) => _recovery(context, streamError!, onRetryStream),
        if (error != null && items.isEmpty)
          (context) => _recovery(context, error!, onRetry)
        else if (isLoading && items.isEmpty)
          (_) => const ListSkeleton()
        else if (visibleItems.isEmpty &&
            error == null &&
            moreError == null &&
            !isLoadingMore &&
            !isLoading)
          (context) => nextCursor == null
              ? _buildEmptyState(context)
              : Padding(
                  padding: const EdgeInsets.only(top: Space.xl),
                  child: Text(
                    context.l.noMatchingLoadedAlerts,
                    textAlign: TextAlign.center,
                  ),
                )
        else if (visibleItems.isNotEmpty)
          ..._buildInbox(visibleItems),
        if (error != null && items.isNotEmpty)
          (context) => Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: _recovery(context, error!, onRetry),
          ),
        if (isLoading && items.isNotEmpty || isLoadingMore)
          (context) => Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            child: SadaMotion.shouldReduceMotion(context)
                ? SadaLoadingIndicator(showLabel: true)
                : LinearProgressIndicator(semanticsLabel: context.l.loading),
          ),
        if (moreError != null)
          (context) => Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: _recovery(context, moreError!, onRetry),
          ),
        if (nextCursor != null && moreError == null && !isLoadingMore)
          (context) => Padding(
            padding: const EdgeInsets.only(top: Space.md),
            child: Center(
              child: OutlinedButton.icon(
                onPressed: busy || isLoading ? null : onLoadMore,
                icon: const Icon(Icons.expand_more),
                label: Text(context.l.showMore),
              ),
            ),
          ),
      ];

  Widget _recovery(BuildContext context, Object failure, VoidCallback retry) =>
      Card.filled(
        margin: EdgeInsets.zero,
        color: context.colors.surfaceContainerHigh,
        shape: SadaShapes.surface,
        child: RequestFeedback(failure, retry),
      );

  Iterable<Widget Function(BuildContext)> _buildInbox(
    List<InboxItem> items,
  ) sync* {
    final now = DateTime.now();
    for (final day in AlertDay.values) {
      final entries = items.where((item) => alertDay(item, now) == day);
      final groups = groupAlerts(entries);
      if (groups.isEmpty) continue;
      if (filter != NotificationFilter.unread || day != AlertDay.today) {
        yield (context) => Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            Space.sm,
            Space.sm,
            Space.sm,
            Space.sm,
          ),
          child: Semantics(
            header: true,
            child: Text(switch (day) {
              AlertDay.today => context.l.today,
              AlertDay.yesterday => context.l.alertYesterday,
              AlertDay.earlier => context.l.earlier,
            }, style: context.text.labelLarge),
          ),
        );
      }
      for (final (index, group) in groups.indexed) {
        if (index != 0) yield (_) => const SizedBox(height: Space.xs);
        if (group.length == 1) {
          final item = group.first;
          final first = index == 0;
          final last = index == groups.length - 1;
          yield (context) => _row(context, item, first: first, last: last);
        } else {
          yield (context) => _buildGroup(context, group);
        }
      }
    }
  }

  Widget _row(
    BuildContext context,
    InboxItem item, {
    bool first = true,
    bool last = true,
    bool compact = false,
  }) {
    final swipe = onSwipeChanged;
    final itemBusy = busy || busyIds.contains(item.id);
    // Logical sides only: SwipeActionReveal mirrors the gesture in RTL,
    // so remove stays on the leading side in both directions.
    final selectedSide = swipe != null && revealedAlert?.id == item.id
        ? revealedAlert?.side
        : null;
    final side = item.read && selectedSide == SwipeRevealSide.trailing
        ? null
        : selectedSide;
    final row = LiveAlertRow(
      key: ValueKey(item.id),
      item: item,
      title: compact && item.body?.trim().isNotEmpty == true
          ? item.body!
          : _title(context, item),
      imageOrigin: imageOrigin,
      busy: itemBusy,
      relationshipBusy: relationshipBusyIds.contains(item.actorId),
      action: actionFor(item),
      roomStatus: roomStatusFor(item),
      onOpen: () => side != null ? swipe!(item.id, null) : onOpen(item),
      onOpenProfile: () => onOpenProfile(item),
      onMessage: onMessage != null && canMessageAlert(item, viewerId)
          ? () => onMessage!(item)
          : null,
      messageBusy: messageBusy || messageBusyId == item.id,
      onMarkRead: () => onMarkRead(item),
      onRemove: () => onRemove(item),
      onFollowBack: () => onFollowBack(item),
      onUnfollow: () => onUnfollow(item),
      onToggleLiveAlerts: (previous) => onToggleLiveAlerts(item, previous),
      first: first,
      last: last,
      compact: compact,
      resolveRelationships: true,
    );
    if (swipe == null) return row;
    final remove = (
      label: context.l.alertSwipeRemove,
      icon: Icons.delete_outline,
      onPressed: () => onRemove(item),
    );
    final read = (
      label: context.l.markOneRead,
      icon: Icons.done,
      onPressed: () => onMarkRead(item),
    );
    return SwipeActionReveal(
      key: ValueKey('alert-swipe-${item.id}'),
      side: side,
      enabled: !itemBusy,
      destructiveSide: SwipeRevealSide.leading,
      onFullSwipe: remove.onPressed,
      onSideChanged: (side) => swipe(item.id, side),
      actions: [if (!item.read) read],
      leadingActions: [remove],
      child: row,
    );
  }

  Widget _buildGroup(BuildContext context, List<InboxItem> items) {
    final first = items.first;
    final unread = items.where((item) => !item.read).length;
    final actor = first.actor?.trim().isNotEmpty == true
        ? first.actor!
        : context.l.someone;
    final followerNames = [
      for (final item in items)
        if (item.actor?.trim().isNotEmpty == true) item.actor!.trim(),
    ];
    final title = switch (first.type) {
      'NEW_FOLLOWER' when followerNames.length >= 2 && items.length > 2 =>
        context.l.alertGroupedFollowersNamed(
          followerNames.take(2).join(', '),
          items.length - 2,
        ),
      'NEW_FOLLOWER' => context.l.alertGroupedFollowers(items.length),
      'HOST_WENT_LIVE' => context.l.alertGroupedRooms(actor, items.length),
      'COMMENT_MENTION'
          when items.every((item) => item.type == 'COMMENT_MENTION') =>
        context.l.alertGroupedMentions(items.length, actor),
      'COMMENT_REPLY'
          when items.every((item) => item.type == 'COMMENT_REPLY') =>
        context.l.alertGroupedReplies(items.length, actor),
      _ => context.l.alertGroupedComments(actor, items.length),
    };
    final live = <String, InboxItem>{};
    if (first.type == 'HOST_WENT_LIVE') {
      for (final item in items) {
        final action = actionFor(item);
        if (item.referenceId != null &&
            (action == AlertAction.join ||
                action == AlertAction.returnToRoom)) {
          live.putIfAbsent(item.referenceId!, () => item);
        }
      }
    }
    final shortcut = live.length == 1 ? live.values.first : null;
    return _AlertDigestCard(
      key: ValueKey('alert-digest-card-${items.last.id}'),
      digestKey: PageStorageKey('alert-digest-${items.last.id}'),
      title: Text(
        title,
        style: context.text.titleSmall?.copyWith(
          fontWeight: unread > 0 ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      subtitle: unread == 0 && live.length < 2
          ? null
          : Text(
              [
                if (unread > 0) context.l.navUnreadAlerts(unread),
                if (live.length > 1) context.l.alertViewLiveRooms,
              ].join(' · '),
            ),
      leading: _DigestAvatar(items: items, imageOrigin: imageOrigin),
      unread: unread > 0,
      collapsedAction: shortcut == null
          ? null
          : FilledButton.tonalIcon(
              style: context.tonalActionStyle,
              onPressed: busy ? null : () => onOpen(shortcut),
              icon: Icon(
                actionFor(shortcut) == AlertAction.returnToRoom
                    ? Icons.arrow_forward_rounded
                    : Icons.headphones_outlined,
              ),
              label: Text(
                alertActionLabel(context, actionFor(shortcut)) ??
                    context.l.join,
              ),
            ),
      children: [
        for (final (index, item) in items.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xxs),
            child: _row(
              context,
              item,
              first: index == 0,
              last: index == items.length - 1,
              compact: first.type != 'NEW_FOLLOWER',
            ),
          ),
      ],
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final (icon, title, message, action) = switch (filter) {
      NotificationFilter.unread => (
        Icons.done_all,
        context.l.caughtUp,
        '',
        context.l.all,
      ),
      NotificationFilter.live => (
        Icons.headphones,
        context.l.noRoomAlerts,
        context.l.roomAlertsEmpty,
        context.l.browseRooms,
      ),
      NotificationFilter.social => (
        Icons.people_outline,
        context.l.noSocialAlerts,
        context.l.socialAlertsEmpty,
        context.l.findPeople,
      ),
      NotificationFilter.all => (
        Icons.notifications_none,
        context.l.noAlertsYet,
        context.l.activityAlertsEmpty,
        context.l.findPeople,
      ),
    };
    return EmptyContent(
      icon: icon,
      text: title,
      action: Column(
        children: [
          if (message.isNotEmpty) ...[
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: Space.sm),
          ],
          FilledButton.tonal(
            style: context.tonalActionStyle,
            onPressed: onEmptyAction,
            child: Text(action),
          ),
        ],
      ),
    );
  }

  String _title(BuildContext context, InboxItem item) {
    final supplied = item.title?.trim();
    if (supplied != null &&
        supplied.isNotEmpty &&
        supplied.toLowerCase() != 'notification') {
      return supplied;
    }
    final actor = item.actor?.trim();
    final name = actor == null || actor.isEmpty ? context.l.someone : actor;
    return switch (item.type) {
      'NEW_FOLLOWER' => context.l.alertFollower(name),
      'HOST_WENT_LIVE' => context.l.alertWentLive(name),
      'ROOM_DIRECT_INVITE' => context.l.alertRoomInvite(name),
      'COMMENT_MENTION' => context.l.alertMention(name),
      'COMMENT_REPLY' => context.l.alertReply(name),
      _ => context.l.alerts,
    };
  }
}

/// Native expansion owns state/semantics. The collapsed shortcut is useful
/// only until the actual room row is visible, so it must not compete with it.
class _AlertDigestCard extends StatefulWidget {
  const _AlertDigestCard({
    required this.digestKey,
    required this.title,
    required this.subtitle,
    required this.leading,
    required this.unread,
    required this.children,
    required this.collapsedAction,
    super.key,
  });

  final PageStorageKey<String> digestKey;
  final Widget title;
  final Widget? subtitle;
  final Widget leading;
  final bool unread;
  final List<Widget> children;
  final Widget? collapsedAction;

  @override
  State<_AlertDigestCard> createState() => _AlertDigestCardState();
}

class _AlertDigestCardState extends State<_AlertDigestCard> {
  final _controller = ExpansibleController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Card.filled(
    margin: EdgeInsets.zero,
    semanticContainer: false,
    color: widget.unread
        ? context.colors.surfaceContainer
        : context.colors.surfaceContainerLow,
    shape: SadaShapes.surface,
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExpansionTile(
          key: widget.digestKey,
          controller: _controller,
          title: widget.title,
          subtitle: widget.subtitle,
          leading: widget.leading,
          expansionAnimationStyle: SadaMotion.controlSheet(context),
          shape: const Border(),
          collapsedShape: const Border(),
          childrenPadding: const EdgeInsets.symmetric(
            horizontal: Space.sm,
            vertical: Space.xs,
          ),
          children: widget.children,
        ),
        if (widget.collapsedAction case final action?)
          ListenableBuilder(
            listenable: _controller,
            builder: (context, child) => AnimatedSize(
              duration: SadaMotion.duration(context, SadaMotion.standard),
              curve: SadaMotion.effectsCurve,
              alignment: AlignmentDirectional.topStart,
              child: _controller.isExpanded ? const SizedBox.shrink() : child!,
            ),
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: SadaLayout.stacksForLargeText(context, at: 14)
                    ? Space.sm
                    : Space.xxxxl + Space.lg,
                end: Space.sm,
                bottom: Space.xs,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: action,
              ),
            ),
          ),
      ],
    ),
  );
}

class _DigestAvatar extends StatelessWidget {
  const _DigestAvatar({required this.items, required this.imageOrigin});

  final List<InboxItem> items;
  final Uri imageOrigin;

  @override
  Widget build(BuildContext context) {
    final first = items.first;
    final accent = switch (first.type) {
      'NEW_FOLLOWER' || 'HOST_WENT_LIVE' => SadaAccent.coral,
      _ => SadaAccent.lavender,
    };
    final isFollowerDigest = first.type == 'NEW_FOLLOWER';
    return ExcludeSemantics(
      child: SizedBox(
        width: isFollowerDigest ? 48 : 40,
        height: 40,
        child: Stack(
          alignment: AlignmentDirectional.centerStart,
          children: [
            PersonAvatar(
              first.actor ?? '',
              radius: isFollowerDigest ? 15 : 19,
              imageUrl: first.actorAvatarUrl,
              imageOrigin: imageOrigin,
            ),
            if (isFollowerDigest)
              PositionedDirectional(
                end: 0,
                child: PersonAvatar(
                  items[1].actor ?? '',
                  radius: 15,
                  imageUrl: items[1].actorAvatarUrl,
                  imageOrigin: imageOrigin,
                ),
              )
            else
              Align(
                alignment: AlignmentDirectional.bottomEnd,
                child: SadaAccentIcon(
                  icon: first.type == 'HOST_WENT_LIVE'
                      ? Icons.graphic_eq
                      : Icons.forum_outlined,
                  accent: accent,
                  extent: 20,
                  shape: first.type == 'HOST_WENT_LIVE'
                      ? SadaShapes.voiceGlyph
                      : SadaShapes.large,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
