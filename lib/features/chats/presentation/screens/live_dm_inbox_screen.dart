import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';
import 'package:sadafm_mobile/design_system/content_sheet.dart';

import 'dart:async';

import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/design_system/context_menu.dart';

import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_inbox_row.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_inbox_controls.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_recipient_row.dart';
import 'package:sadafm_mobile/design_system/swipe_action_reveal.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/data/dm_pins.dart';
import 'package:sadafm_mobile/features/chats/presentation/providers/dm_pins_provider.dart';
import 'package:sadafm_mobile/features/chats/presentation/providers/dm_providers.dart';
import 'package:sadafm_mobile/features/notifications/presentation/widgets/list_skeleton.dart';
import 'package:sadafm_mobile/features/people/data/people_api.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';

class LiveDmInboxScreen extends ConsumerStatefulWidget {
  const LiveDmInboxScreen({super.key});
  @override
  ConsumerState<LiveDmInboxScreen> createState() => _InboxState();
}

enum _InboxAction { mute, archive }

class _InboxState extends ConsumerState<LiveDmInboxScreen> {
  DmInboxTab _tab = DmInboxTab.primary;
  final _cursors = <String?>[null];
  final _searchController = TextEditingController();
  String _query = '';
  bool _unreadOnly = false;
  bool _opening = false;
  ({String id, SwipeRevealSide side})? _revealed;
  final _updating = <String>{};

  /// Optimistic mute/archive state, keyed by conversation. It matches the
  /// confirmed server state after success, so it can stay until the next
  /// fresh page replaces the row; undo simply flips it back.
  final _overrides = <String, ({bool? muted, bool? archived})>{};

  DmConversation _effective(DmConversation chat) {
    final override = _overrides[chat.id];
    if (override == null) return chat;
    return chat.copyWith(muted: override.muted, archived: override.archived);
  }

  void _savedSnackBar(String message, VoidCallback undo) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(label: context.l.undo, onPressed: undo),
      ),
    );
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _select(int index) => setState(() {
    final tab = switch (index) {
      2 => DmInboxTab.requests,
      3 => DmInboxTab.archived,
      _ => DmInboxTab.primary,
    };
    _unreadOnly = index == 1;
    _revealed = null;
    if (_tab == tab) return;
    _tab = tab;
    _cursors
      ..clear()
      ..add(null);
  });

  bool _canPin(DmConversation chat) =>
      chat.active && !chat.incomingRequest && !chat.archived;

  Future<void> _togglePin(
    DmConversation chat,
    String account,
    bool pinned,
  ) async {
    if (_updating.contains(chat.id)) return;
    setState(() => _updating.add(chat.id));
    try {
      await setDmPinned(account, chat.id, !pinned);
      if (!mounted) return;
      ref.invalidate(dmPinsProvider(account));
      _savedSnackBar(
        pinned ? context.l.chatSavedUnpinned : context.l.chatSavedPinned,
        () => _togglePin(chat, account, !pinned),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _updating.remove(chat.id));
    }
  }

  Future<void> _updateConversation(
    DmConversation rawChat,
    _InboxAction action,
  ) async {
    if (_updating.contains(rawChat.id)) return;
    final chat = _effective(rawChat);
    final previous = _overrides[chat.id];
    setState(() {
      _updating.add(chat.id);
      _overrides[chat.id] = action == _InboxAction.mute
          ? (muted: !chat.muted, archived: previous?.archived)
          : (muted: previous?.muted, archived: !chat.archived);
    });
    try {
      final api = ref.read(dmApiProvider);
      if (action == _InboxAction.mute) {
        await api.mute(
          chat.id,
          chat.muted ? null : DateTime.now().add(const Duration(days: 1)),
        );
      } else {
        await api.archive(chat.id, !chat.archived);
      }
      if (!mounted) return;
      ref.invalidate(dmInboxProvider);
      _savedSnackBar(switch (action) {
        _InboxAction.mute =>
          chat.muted ? context.l.chatSavedUnmuted : context.l.chatSavedMuted,
        _InboxAction.archive =>
          chat.archived
              ? context.l.chatSavedUnarchived
              : context.l.chatSavedArchived,
      }, () => _updateConversation(chat, action));
    } catch (error) {
      if (mounted) {
        setState(() {
          if (previous == null) {
            _overrides.remove(chat.id);
          } else {
            _overrides[chat.id] = previous;
          }
        });
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _updating.remove(chat.id));
    }
  }

  Widget _conversationRow(
    DmConversation chat,
    DmPeer? peer,
    Uri? imageOrigin,
    String? account,
    Set<String>? pins,
  ) {
    chat = _effective(chat);
    final busy = _updating.contains(chat.id);
    final supportsSwipe =
        chat.active && SadaLayout.windowMode(context) == SadaWindowMode.compact;
    final revealed = supportsSwipe && !busy && _revealed?.id == chat.id;
    final canPin = account != null && pins != null && _canPin(chat);
    final pinned = canPin && pins.contains(chat.id);
    final pinLabel = pinned ? context.l.dmUnpin : context.l.dmPin;
    void togglePin() {
      if (canPin) _togglePin(chat, account, pinned);
    }

    final archiveLabel = chat.archived
        ? context.l.dmUnarchive
        : context.l.dmArchive;
    final muteLabel = chat.muted ? context.l.unmute : context.l.dmMuteDay;
    void reveal(SwipeRevealSide? side) {
      if (side == null && _revealed?.id != chat.id) return;
      setState(
        () => _revealed = side == null ? null : (id: chat.id, side: side),
      );
    }

    final pinActions = [
      if (canPin)
        SadaMenuAction(
          label: pinLabel,
          icon: pinned ? Icons.push_pin_outlined : Icons.push_pin,
          onPressed: togglePin,
        ),
    ];
    final conversationActions = [
      SadaMenuAction(
        label: muteLabel,
        icon: chat.muted
            ? Icons.notifications_active_outlined
            : Icons.notifications_off_outlined,
        onPressed: () => _updateConversation(chat, _InboxAction.mute),
      ),
      SadaMenuAction(
        label: archiveLabel,
        icon: chat.archived ? Icons.unarchive_outlined : Icons.archive_outlined,
        onPressed: () => _updateConversation(chat, _InboxAction.archive),
      ),
    ];
    final row = ChatInboxRow(
      name: peer?.name ?? context.l.dmUnknownPeer,
      avatarUrl: peer?.avatar,
      imageOrigin: imageOrigin,
      preview:
          chat.preview ??
          (chat.incomingRequest
              ? context.l.messageRequests
              : context.l.startChat),
      unread: chat.unreadCount > 0,
      request: chat.incomingRequest,
      unreadCount: chat.unreadCount,
      muted: chat.muted,
      pinned: pinned,
      time: chat.lastMessageAt,
      menuItems: [...pinActions, ...conversationActions],
      menuEnabled: !busy,
      onMenuOpen: () => reveal(null),
      onTap: () {
        if (revealed) {
          reveal(null);
        } else {
          context.push('/chat/${Uri.encodeComponent(chat.id)}');
        }
      },
    );
    return Padding(
      key: ValueKey('dm-inbox-${chat.id}'),
      padding: const EdgeInsets.only(bottom: Space.xs),
      child: supportsSwipe
          ? SwipeActionReveal(
              side: revealed ? _revealed?.side : null,
              onSideChanged: reveal,
              leadingActions: chatSwipeActions(pinActions),
              enabled: !busy,
              actions: chatSwipeActions(conversationActions),
              child: row,
            )
          : row,
    );
  }

  Future<void> _newChat(List<DmPeer> recent) async {
    if (_opening) return;
    final member = await showSadaContentSheet<DmPeer>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      shape: SadaShapes.sheet,
      builder: (_) => _RecipientSheet(recent: recent),
    );
    if (!mounted || member == null) return;
    setState(() => _opening = true);
    try {
      final chat = await ref.read(dmApiProvider).open(member.id);
      if (!mounted) return;
      ref.invalidate(dmInboxProvider);
      context.push('/chat/${Uri.encodeComponent(chat.id)}');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final queries = [
      for (final cursor in _cursors) (tab: _tab, cursor: cursor),
    ];
    final pages = queries
        .map((query) => ref.watch(dmInboxProvider(query)))
        .toList();
    final seen = <String>{};
    final liveRows = [
      for (final page in pages)
        if (page.asData?.value case final value?)
          for (final item in value.page.items)
            if (seen.add(item.id)) (chat: item, peer: value.peers[item.peerId]),
    ];
    // Stale-while-refreshing: the saved first page renders immediately on a
    // cold start (and stays during an outage) until the live page lands.
    // A live empty page wins over the cache; it is never resurrected.
    final cache = ref.watch(dmInboxCacheProvider(_tab));
    final usingCache =
        liveRows.isEmpty &&
        cache != null &&
        cache.page.items.isNotEmpty &&
        (pages.first.isLoading || pages.first.hasError);
    final rows = usingCache
        ? [
            for (final item in cache.page.items)
              (chat: item, peer: cache.peers[item.peerId]),
          ]
        : liveRows;
    final firstLoadSkeleton =
        !usingCache && rows.isEmpty && pages.first.isLoading;
    final account = ref.watch(sessionProvider).value;
    final pins = account == null
        ? null
        : ref.watch(dmPinsProvider(account)).value;
    bool isPinned(DmConversation chat) =>
        _canPin(chat) && (pins?.contains(chat.id) ?? false);
    final query = _query.trim().toLowerCase();
    final filtered = rows
        .where(
          (row) =>
              // Optimistic archive/unarchive moves the row out of this tab
              // immediately; the refreshed page confirms it.
              _effective(row.chat).archived == (_tab == DmInboxTab.archived) &&
              (!_unreadOnly || row.chat.unreadCount > 0) &&
              (query.isEmpty ||
                  (row.peer?.name.toLowerCase().contains(query) ?? false) ||
                  (row.peer?.username?.toLowerCase().contains(query) ??
                      false) ||
                  (row.chat.preview?.toLowerCase().contains(query) ?? false)),
        )
        .toList();
    // Stable partition: pinning is local and never changes service ordering
    // within either group or fetches additional pages.
    final ordered = [
      for (final row in filtered)
        if (isPinned(row.chat)) row,
      for (final row in filtered)
        if (!isPinned(row.chat)) row,
    ];
    final imageOrigin = Uri.tryParse(
      ref.watch(configurationProvider).userOrigin,
    );
    final recentPeers = _tab == DmInboxTab.primary
        ? {
            for (final row in rows)
              if (row.chat.active && row.peer != null) row.peer!.id: row.peer!,
          }.values.take(5).toList()
        : const <DmPeer>[];
    return ChatInboxScaffold(
      onCompose: _opening ? null : () => _newChat(recentPeers),
      body: RefreshIndicator(
        onRefresh: () async {
          setState(() {
            _revealed = null;
            _cursors
              ..clear()
              ..add(null);
          });
          if (account != null) ref.invalidate(dmPinsProvider(account));
          final provider = dmInboxProvider((tab: _tab, cursor: null));
          ref.invalidate(provider);
          try {
            await ref.read(provider.future);
          } catch (_) {
            // The page already renders the error and retry action.
          }
        },
        child: Builder(
          builder: (context) {
            // Lazy rows: only builder closures are created up front.
            final entries = <Widget Function(BuildContext)>[
              (_) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ChatInboxControls(
                    hint: context.l.dmSearchLoaded,
                    controller: _searchController,
                    onSearch: (value) => setState(() {
                      _query = value;
                      _revealed = null;
                    }),
                    filters: [
                      context.l.all,
                      context.l.unread,
                      context.l.requests,
                      context.l.dmArchived,
                    ],
                    selected: switch (_tab) {
                      DmInboxTab.primary => _unreadOnly ? 1 : 0,
                      DmInboxTab.requests => 2,
                      DmInboxTab.archived => 3,
                    },
                    onSelect: _select,
                  ),
                  const SizedBox(height: Space.xs),
                  if (query.isNotEmpty &&
                      pages.last.asData?.value.page.nextCursor != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.xs),
                      child: Text(
                        context.l.dmSearchLoadedOnlyHint,
                        style: context.text.bodySmall?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  if (usingCache)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Space.xs),
                      child: Text(
                        context.l.chatsStaleSaved(
                          MaterialLocalizations.of(context).formatTimeOfDay(
                            TimeOfDay.fromDateTime(cache.savedAt.toLocal()),
                            alwaysUse24HourFormat:
                                MediaQuery.alwaysUse24HourFormatOf(context),
                          ),
                        ),
                        style: context.text.bodySmall?.copyWith(
                          color: context.colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
              if (firstLoadSkeleton) (_) => const ListSkeleton(),
              for (final row in ordered)
                (_) => _conversationRow(
                  row.chat,
                  row.peer,
                  imageOrigin,
                  account,
                  pins,
                ),
              if (!usingCache &&
                  !firstLoadSkeleton &&
                  filtered.isEmpty &&
                  pages.every((page) => page.hasValue) &&
                  (!_unreadOnly ||
                      pages.last.asData?.value.page.nextCursor == null))
                (_) => EmptyContent(
                  icon: query.isEmpty
                      ? Icons.chat_bubble_outline
                      : Icons.search_off,
                  text: query.isNotEmpty
                      ? context.l.dmNoLoadedMatches
                      : _tab == DmInboxTab.requests
                      ? context.l.noRequests
                      : _unreadOnly
                      ? context.l.noUnreadChats
                      : context.l.noChats,
                ),
              for (final (index, page) in pages.indexed)
                if (page.hasError)
                  (_) => RequestFeedback(
                    page.error!,
                    () => ref.invalidate(dmInboxProvider(queries[index])),
                  )
                else if (page.isLoading && !firstLoadSkeleton && !usingCache)
                  (_) => const Center(
                    child: SadaLoadingIndicator(showLabel: true),
                  ),
              if (!usingCache)
                if (pages.last.asData?.value.page.nextCursor case final cursor?)
                  if (!_cursors.contains(cursor))
                    (_) => Center(
                      child: TextButton(
                        onPressed: () => setState(() => _cursors.add(cursor)),
                        child: Text(context.l.showMore),
                      ),
                    ),
            ];
            return PageBody.builder(
              topPadding: Space.sm,
              bottomPadding: Space.xl + ChatComposeFab.scrollClearance(context),
              itemCount: entries.length,
              itemBuilder: (context, index) => entries[index](context),
            );
          },
        ),
      ),
    );
  }
}

final _recipientSearch = FutureProvider.autoDispose
    .family<List<DmPeer>, String>((ref, query) async {
      final people = PeopleApi(ref.watch(userClientProvider));
      // Resolve the account first so its initial loading-to-ready transition
      // cannot repeat the search or temporarily include the current user.
      final ownId = (await ref.watch(memberProfileProvider.future))?.id;
      final response = await people.search(query);
      return (response.data as List)
          .cast<Map<String, dynamic>>()
          .map(DmPeer.fromJson)
          .where((peer) => peer.id != ownId)
          .toList();
    }, retry: (_, _) => null);

class _RecipientSheet extends ConsumerStatefulWidget {
  const _RecipientSheet({required this.recent});
  final List<DmPeer> recent;

  @override
  ConsumerState<_RecipientSheet> createState() => _RecipientState();
}

class _RecipientState extends ConsumerState<_RecipientSheet> {
  final _input = TextEditingController();
  Timer? _debounce;
  String _typed = '';
  String _query = '';

  bool _wasComposing = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(_compositionChanged);
  }

  void _compositionChanged() {
    final value = _input.value;
    final composing =
        value.isComposingRangeValid && !value.composing.isCollapsed;
    final committed = _wasComposing && !composing;
    _wasComposing = composing;
    if (composing) _debounce?.cancel();
    if (committed) _changeQuery(value.text);
  }

  void _changeQuery(String value) {
    _debounce?.cancel();
    final text = committedUtf16Input(_input, peopleSearchLimit);
    if (text == null) {
      setState(() {
        _typed = value.trim();
        _query = '';
      });
      return;
    }
    final query = text.trim();
    setState(() => _typed = query);
    if (query.runes.length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) setState(() => _query = query);
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final result = _typed == _query && _query.runes.length >= 2
        ? ref.watch(_recipientSearch(_query))
        : null;
    final imageOrigin = Uri.tryParse(
      ref.watch(configurationProvider).userOrigin,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, bounds) => SizedBox(
            height: (MediaQuery.sizeOf(context).height * .70)
                .clamp(0, bounds.maxHeight)
                .toDouble(),
            child: CustomScrollView(
              controller: sadaSheetScrollController(context),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  sliver: SliverList.list(
                    children: [
                      Text(context.l.newChat, style: context.text.sheetTitle),
                      const SizedBox(height: Space.sm),
                      ChatRecipientSearch(
                        fieldKey: const ValueKey('dm-recipient-search'),
                        controller: _input,
                        autofocus: widget.recent.isEmpty,
                        onChanged: _changeQuery,
                      ),
                      const SizedBox(height: Space.sm),
                    ],
                  ),
                ),
                if (result == null &&
                    _typed.isEmpty &&
                    widget.recent.isNotEmpty)
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                    sliver: SliverList.list(
                      children: [
                        ChatRecipientHeading(
                          context.l.dmRecentChats,
                          recent: true,
                        ),
                        for (final (index, peer) in widget.recent.indexed) ...[
                          if (index > 0) const SizedBox(height: Space.xxs),
                          ChatRecipientRow(
                            name: peer.name,
                            username: peer.username,
                            recent: true,
                            avatarUrl: peer.avatar,
                            imageOrigin: imageOrigin,
                            first: index == 0,
                            last: index == widget.recent.length - 1,
                            onTap: () => Navigator.pop(context, peer),
                          ),
                        ],
                      ],
                    ),
                  )
                else if (result == null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.lg),
                      child: Text(context.l.dmSearchPeopleHint),
                    ),
                  )
                else
                  result.when(
                    loading: () => const SliverToBoxAdapter(
                      child: Center(
                        child: SadaLoadingIndicator(showLabel: true),
                      ),
                    ),
                    error: (error, _) => SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(Space.lg),
                        child: RequestFeedback(
                          error,
                          () => ref.invalidate(_recipientSearch(_query)),
                        ),
                      ),
                    ),
                    data: (peers) => peers.isEmpty
                        ? SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.all(Space.lg),
                              child: Text(context.l.noPeopleFoundTryShorter),
                            ),
                          )
                        : SliverPadding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: Space.lg,
                            ),
                            sliver: SliverList.separated(
                              itemCount: peers.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: Space.xxs),
                              itemBuilder: (context, index) {
                                final peer = peers[index];
                                return ChatRecipientRow(
                                  name: peer.name,
                                  username: peer.username,
                                  avatarUrl: peer.avatar,
                                  imageOrigin: imageOrigin,
                                  first: index == 0,
                                  last: index == peers.length - 1,
                                  onTap: () => Navigator.pop(context, peer),
                                );
                              },
                            ),
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
