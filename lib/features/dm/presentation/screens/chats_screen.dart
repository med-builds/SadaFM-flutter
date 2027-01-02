import 'package:cached_network_image/cached_network_image.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../../people/data/users_api.dart';
import '../../data/dm_api.dart';
import '../../models/dm_models.dart';
import '../providers/dm_inbox_controller.dart';

enum _ChatsSegment { all, unread, requests, archived }

/// Web-styled Direct Messages inbox with `New chat` pill button, pill search
/// bar, 4-segment track (`All` | `Unread` | `Requests` | `Archived`), clean
/// conversation rows, and native M3 bottom sheet actions.
final class ChatsScreen extends ConsumerStatefulWidget {
  const ChatsScreen({super.key});

  @override
  ConsumerState<ChatsScreen> createState() => _ChatsScreenState();
}

final class _ChatsScreenState extends ConsumerState<ChatsScreen> {
  final _searchController = TextEditingController();
  String _query = '';
  bool _unreadOnly = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  _ChatsSegment _activeSegment(DmTab tab) {
    if (tab == DmTab.requests) return _ChatsSegment.requests;
    if (tab == DmTab.archived) return _ChatsSegment.archived;
    return _unreadOnly ? _ChatsSegment.unread : _ChatsSegment.all;
  }

  void _selectSegment(_ChatsSegment segment) {
    HapticFeedback.selectionClick();
    final notifier = ref.read(selectedDmTabProvider.notifier);
    switch (segment) {
      case _ChatsSegment.all:
        setState(() => _unreadOnly = false);
        notifier.select(DmTab.primary);
      case _ChatsSegment.unread:
        setState(() => _unreadOnly = true);
        notifier.select(DmTab.primary);
      case _ChatsSegment.requests:
        setState(() => _unreadOnly = false);
        notifier.select(DmTab.requests);
      case _ChatsSegment.archived:
        setState(() => _unreadOnly = false);
        notifier.select(DmTab.archived);
    }
  }

  String _formatTimestamp(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final min = dt.minute.toString().padLeft(2, '0');
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '$hour12:$min $period';
  }

  Future<void> _openConversationActions(DmConversation conv) async {
    HapticFeedback.selectionClick();
    final api = ref.read(dmApiProvider);
    final inbox = ref.read(dmInboxProvider.notifier);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: Icon(
                conv.muted
                    ? Icons.notifications_active_outlined
                    : Icons.notifications_off_outlined,
              ),
              title: Text(conv.muted ? 'Unmute' : 'Mute for 24 hours'),
              onTap: () async {
                Navigator.of(sheetCtx).pop();
                try {
                  final until = conv.muted
                      ? null
                      : DateTime.now()
                          .toUtc()
                          .add(const Duration(hours: 24))
                          .toIso8601String();
                  await api.muteConversation(conv.id, mutedUntil: until);
                  await inbox.refresh();
                } catch (e) {
                  if (!mounted) return;
                  final f = describeHttpFailure(e, "Couldn't update mute.");
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(f.message)));
                }
              },
            ),
            ListTile(
              leading: Icon(
                conv.archived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
              title: Text(conv.archived ? 'Unarchive' : 'Archive'),
              onTap: () async {
                Navigator.of(sheetCtx).pop();
                try {
                  await api.archiveConversation(
                    conv.id,
                    archived: !conv.archived,
                  );
                  await inbox.refresh();
                } catch (e) {
                  if (!mounted) return;
                  final f = describeHttpFailure(e, "Couldn't update archive.");
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text(f.message)));
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final tab = ref.watch(selectedDmTabProvider);
    final inboxAsync = ref.watch(dmInboxProvider);
    final activeSegment = _activeSegment(tab);

    return Scaffold(
      backgroundColor: scheme.surface,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () => ref.read(dmInboxProvider.notifier).refresh(),
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // Header: "Chats" + teal "New chat" pill button
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          AppLocalizations.of(context).navChats,
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          context.go('/people');
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: scheme.primary,
                          foregroundColor: scheme.onPrimary,
                          shape: const StadiumBorder(),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 18,
                          ),
                        ),
                        icon: const Icon(Icons.edit_outlined, size: 18),
                        label: const Text('New chat'),
                      ),
                    ],
                  ),
                ),
              ),

              // Pill search bar
              SliverPadding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    onChanged: (v) => setState(() => _query = v.trim()),
                    decoration: InputDecoration(
                      hintText: 'Search chats',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear search',
                              icon: const Icon(Icons.close),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                            ),
                      filled: true,
                      fillColor: scheme.surfaceContainerLow,
                      contentPadding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide(
                          color: scheme.primary,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // 4-segment aqua pill track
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
                        _ChatSegmentTab(
                          label: 'All',
                          selected: activeSegment == _ChatsSegment.all,
                          onTap: () => _selectSegment(_ChatsSegment.all),
                        ),
                        _ChatSegmentTab(
                          label: 'Unread',
                          selected: activeSegment == _ChatsSegment.unread,
                          onTap: () => _selectSegment(_ChatsSegment.unread),
                        ),
                        _ChatSegmentTab(
                          label: 'Requests',
                          selected: activeSegment == _ChatsSegment.requests,
                          onTap: () => _selectSegment(_ChatsSegment.requests),
                        ),
                        _ChatSegmentTab(
                          label: 'Archived',
                          selected: activeSegment == _ChatsSegment.archived,
                          onTap: () => _selectSegment(_ChatsSegment.archived),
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
                      describeHttpFailure(error, "Couldn't load chats.");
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
                              ref.read(dmInboxProvider.notifier).refresh(),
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
                data: (conversations) {
                  final needle = _query.toLowerCase();
                  final filtered = conversations.where((c) {
                    if (_unreadOnly &&
                        tab == DmTab.primary &&
                        c.unreadCount <= 0) {
                      return false;
                    }
                    if (needle.isEmpty) return true;
                    return c.peerId.toLowerCase().contains(needle) ||
                        (c.lastMessagePreview ?? '')
                            .toLowerCase()
                            .contains(needle);
                  }).toList();

                  if (filtered.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          16,
                          28,
                          16,
                          110,
                        ),
                        child: Text(
                          switch (activeSegment) {
                            _ChatsSegment.all => 'No conversations yet',
                            _ChatsSegment.unread => 'No unread chats',
                            _ChatsSegment.requests => 'No message requests',
                            _ChatsSegment.archived => 'No archived chats',
                          },
                          style: text.bodyLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    );
                  }
                  return SliverPadding(
                    padding:
                        const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 112),
                    sliver: SliverList.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final conv = filtered[index];
                        return Dismissible(
                          key: ValueKey('chat_swipe_${conv.id}'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            alignment: AlignmentDirectional.centerEnd,
                            padding: const EdgeInsetsDirectional.only(end: 20),
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(18),
                            ),
                            child: Icon(
                              conv.archived
                                  ? Icons.unarchive_outlined
                                  : Icons.archive_outlined,
                              color: scheme.onSecondaryContainer,
                            ),
                          ),
                          confirmDismiss: (_) async {
                            HapticFeedback.mediumImpact();
                            try {
                              await ref.read(dmApiProvider).archiveConversation(
                                    conv.id,
                                    archived: !conv.archived,
                                  );
                              await ref.read(dmInboxProvider.notifier).refresh();
                            } catch (e) {
                              if (!context.mounted) return false;
                              final f = describeHttpFailure(
                                e,
                                "Couldn't update archive.",
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(f.message)),
                              );
                              return false;
                            }
                            return false;
                          },
                          child: _ConversationTile(
                            conversation: conv,
                            timestamp: _formatTimestamp(conv.lastMessageAt),
                            onTap: () {
                              HapticFeedback.selectionClick();
                              context.go('/chats/${conv.id}');
                            },
                            onLongPress: () =>
                                unawaited(_openConversationActions(conv)),
                          ),
                        );
                      },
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
}

final class _ChatSegmentTab extends StatelessWidget {
  const _ChatSegmentTab({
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
        color: selected ? scheme.primaryContainer : Colors.transparent,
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
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelLarge?.copyWith(
                    color: selected
                        ? scheme.onPrimaryContainer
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

final class _ConversationTile extends ConsumerWidget {
  const _ConversationTile({
    required this.conversation,
    required this.timestamp,
    required this.onTap,
    required this.onLongPress,
  });

  final DmConversation conversation;
  final String timestamp;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final peer = ref.watch(peerProfileProvider(conversation.peerId)).value;
    final peerName = (peer?.label.trim().isNotEmpty == true)
        ? peer!.label.trim()
        : 'Member';
    final avatarUrl = peer?.avatarUrl;
    final hasAvatar = avatarUrl != null && avatarUrl.startsWith('https://');
    final initial =
        peerName.isNotEmpty ? peerName.substring(0, 1).toUpperCase() : '?';
    final preview = switch (conversation.lastMessageKind) {
      DmKind.voiceNote => 'Voice note',
      DmKind.gif => 'GIF',
      DmKind.roomInvite => 'Live room invite',
      _ => conversation.lastMessagePreview ?? 'Tap to open conversation',
    };

    return Semantics(
      button: true,
      label:
          'Conversation with $peerName, $preview, ${conversation.unreadCount} unread',
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(8, 10, 4, 10),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: scheme.secondaryContainer,
                foregroundColor: scheme.onSecondaryContainer,
                foregroundImage:
                    hasAvatar ? CachedNetworkImageProvider(avatarUrl) : null,
                onForegroundImageError: hasAvatar ? (_, __) {} : null,
                child: Text(
                  initial,
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            peerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        if (conversation.muted)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(start: 4),
                            child: Icon(
                              Icons.notifications_off_outlined,
                              size: 15,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      preview,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: conversation.unreadCount > 0
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (timestamp.isNotEmpty)
                    Text(
                      timestamp,
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (conversation.unreadCount > 0) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsetsDirectional.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${conversation.unreadCount}',
                        style: text.labelSmall?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}
