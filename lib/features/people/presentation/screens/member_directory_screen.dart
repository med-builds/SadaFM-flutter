import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoDialogAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';
import 'package:sadafm_mobile/features/people/data/people_api.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/presentation/providers/dm_providers.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';
import 'package:sadafm_mobile/features/people/models/member_page.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/people/data/presence_api.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';
import 'package:sadafm_mobile/l10n/country_labels.dart';
import 'package:sadafm_mobile/features/people/presentation/providers/member_directory.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/member_directory_filter_sheet.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/live_notifications_sheet.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/member_directory_view.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

class MemberDirectoryScreen extends ConsumerStatefulWidget {
  const MemberDirectoryScreen({this.list = 'matches', super.key});

  final String list;

  @override
  ConsumerState<MemberDirectoryScreen> createState() => _MemberDirectoryState();
}

class _MemberDirectoryState extends ConsumerState<MemberDirectoryScreen>
    with RestorationMixin {
  static const _searchDelay = Duration(milliseconds: 300);

  Timer? _searchDebounce;
  TextEditingController? _observedSearch;
  bool _wasComposing = false;
  final RestorableString _searchTerm = RestorableString('');
  late final RestorableString _directoryView = RestorableString(
    _isConnections ? widget.list : 'for-you',
  );
  final RestorableString _exploreDraft = RestorableString('');
  final RestorableString _spokenLanguageFilter = RestorableString('');
  final RestorableString _learningLanguageFilter = RestorableString('');
  final RestorableTextEditingController _searchController =
      RestorableTextEditingController();
  final RestorableDouble _scrollOffset = RestorableDouble(0);
  final RestorableDouble _exploreScrollOffset = RestorableDouble(0);
  final ScrollController _scrollController = ScrollController();
  final Map<String, List<MemberQuery>> _pagesByMode = {};
  List<MemberQuery> get _nextPages =>
      _pagesByMode.putIfAbsent(_directoryView.value, () => []);
  RestorableDouble get _activeScrollOffset =>
      ['explore', 'following'].contains(_directoryView.value)
      ? _exploreScrollOffset
      : _scrollOffset;
  final Set<String> _membersBeingUpdated = {};

  /// Optimistic follow state and blocked-row hiding. Applying these locally
  /// (instead of invalidating every directory page) keeps scroll position.
  final Map<String, bool> _followingOverrides = {};
  final Set<String> _blockedIds = {};
  bool _restoreScrollAfterData = false;
  bool _seenDirectory = false;

  @override
  String? get restorationId => 'member_directory_${widget.list}';

  bool get _isConnections =>
      widget.list == 'followers' || widget.list == 'following';

  String? get _spokenFilter =>
      _spokenLanguageFilter.value.isEmpty ? null : _spokenLanguageFilter.value;
  String? get _learningFilter => _learningLanguageFilter.value.isEmpty
      ? null
      : _learningLanguageFilter.value;

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_searchTerm, 'search_term');
    registerForRestoration(_directoryView, 'directory_view');
    registerForRestoration(_exploreDraft, 'explore_draft');
    registerForRestoration(_spokenLanguageFilter, 'spoken_language_filter');
    registerForRestoration(_learningLanguageFilter, 'learning_language_filter');
    registerForRestoration(_searchController, 'search_controller');
    registerForRestoration(_scrollOffset, 'scroll_offset');
    registerForRestoration(_exploreScrollOffset, 'explore_scroll_offset');
    _searchDebounce?.cancel();
    _observedSearch?.removeListener(_compositionChanged);
    _observedSearch = _searchController.value;
    // Restored input may predate the UTF-16 limit. No incomplete composition
    // is carried across a process restart.
    _observedSearch!.clearComposing();
    final restored = committedUtf16Input(_observedSearch!, peopleSearchLimit)!;
    _searchTerm.value = restored.trim();
    _exploreDraft.value = const Utf16LengthFormatter(peopleSearchLimit)
        .formatEditUpdate(
          TextEditingValue.empty,
          TextEditingValue(text: _exploreDraft.value),
        )
        .text;
    _wasComposing = false;
    _observedSearch!.addListener(_compositionChanged);
    if (widget.list == 'matches' && _searchTerm.value.isNotEmpty) {
      _exploreDraft.value = _searchController.value.text;
      _directoryView.value = 'explore';
    }
    if (_isConnections) {
      if (!['followers', 'following'].contains(_directoryView.value)) {
        _directoryView.value = widget.list;
      }
    } else if (_directoryView.value != 'explore') {
      _directoryView.value = 'for-you';
    }
    _restoreScrollAfterData = _activeScrollOffset.value > 0;
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_captureScrollOffset);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _observedSearch?.removeListener(_compositionChanged);
    _searchController.dispose();
    _searchTerm.dispose();
    _directoryView.dispose();
    _exploreDraft.dispose();
    _spokenLanguageFilter.dispose();
    _learningLanguageFilter.dispose();
    _scrollOffset.dispose();
    _exploreScrollOffset.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  MemberQuery get _rootQuery => (
    term: _isConnections ? '' : _searchTerm.value,
    list: _isConnections
        ? _directoryView.value
        : widget.list == 'matches'
        ? _directoryView.value == 'explore'
              ? 'explore'
              : 'matches'
        : widget.list,
    spokenLanguage: _isConnections ? null : _spokenFilter,
    learningLanguage: _isConnections ? null : _learningFilter,
    afterTime: null,
    afterId: null,
    page: 0,
  );

  void _captureScrollOffset() {
    if (_restoreScrollAfterData || !_scrollController.hasClients) return;
    _activeScrollOffset.value = _scrollController.position.pixels;
  }

  void _restoreScrollOffsetAfterData() {
    if (!_restoreScrollAfterData) return;
    final requestedView = _directoryView.value;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_restoreScrollAfterData ||
          !_scrollController.hasClients ||
          _directoryView.value != requestedView) {
        return;
      }
      final position = _scrollController.position;
      final offset = _activeScrollOffset.value
          .clamp(position.minScrollExtent, position.maxScrollExtent)
          .toDouble();
      _scrollController.jumpTo(offset);
      _restoreScrollAfterData = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pageQueries = [_rootQuery, ..._nextPages];
    final pageStates = [
      for (final query in pageQueries) ref.watch(memberPageProvider(query)),
    ];
    final rootState = pageStates.first;
    final directory = liveDirectoryProvider(null);
    final live = ref.watch(directory);
    final closed = live.value?.closedRoomIds ?? const <String>{};
    if (live.asData != null) _seenDirectory = true;
    ref.listen(directory, (_, next) {
      final update = next.asData?.value;
      if (update == null) return;
      if (_seenDirectory && update.isSnapshot) {
        for (final query in pageQueries) {
          ref.invalidate(memberPagePresenceProvider(query));
        }
      }
      _seenDirectory = true;
    });
    final byId = <String, MemberSummary>{};
    for (var i = 0; i < pageQueries.length; i++) {
      final page = pageStates[i].asData?.value;
      if (page == null || page.members.isEmpty) continue;
      final presence = ref.watch(memberPagePresenceProvider(pageQueries[i]));
      final confirmed = presence.isLoading || presence.hasError
          ? null
          : presence.asData?.value;
      for (final member in page.members) {
        final roomId = confirmed?[member.id];
        byId[member.id] = member.withLiveRoom(
          closed.contains(roomId) ? null : roomId,
        );
      }
    }
    final members = [
      for (final member in byId.values)
        if (!_blockedIds.contains(member.id))
          _followingOverrides.containsKey(member.id)
              ? member.withFollowing(_followingOverrides[member.id]!)
              : member,
    ];
    if (pageStates.every((state) => !state.isLoading)) {
      _restoreScrollOffsetAfterData();
    }

    Object? moreError;
    var isLoadingMore = false;
    MemberQuery? nextPage;
    for (final pageState in pageStates.skip(1)) {
      if (pageState.hasError) moreError = pageState.error;
      isLoadingMore = isLoadingMore || pageState.isLoading;
    }
    for (final pageState in pageStates) {
      if (pageState.asData case final data?) nextPage = data.value.next;
    }

    final profile = ref.watch(memberProfileProvider).asData?.value;
    final nativeLanguages = profile == null
        ? const <String>[]
        : profile.nativeLanguages.isEmpty
        ? [profile.nativeLanguage]
        : profile.nativeLanguages;
    final spokenOptions = _optionsFor(
      profile?.learning ?? const [],
      selected: _spokenFilter,
    );
    final learningOptions = _optionsFor(
      nativeLanguages,
      selected: _learningFilter,
    );
    final imageOrigin = Uri.parse(ref.watch(configurationProvider).userOrigin);

    final newFollowerIds = _rootQuery.list == 'followers' && members.isNotEmpty
        ? ref.watch(unreadFollowerIdsProvider)
        : const <String>{};
    final knownChatPeers = <String>{};
    if (members.isNotEmpty) {
      // Reuse inbox pages already loaded by Chats; never start lookups per row.
      for (final tab in DmInboxTab.values) {
        final inbox = dmInboxProvider((tab: tab, cursor: null));
        if (!ref.watch(inbox.exists)) continue;
        final chats = ref.watch(inbox).asData?.value.page.items ?? [];
        knownChatPeers.addAll(chats.map((chat) => chat.peerId));
      }
    }
    return MemberDirectoryView(
      knownChatPeers: knownChatPeers,
      title: _pageTitle(context),
      list: _rootQuery.list,
      view: _directoryView.value,
      searchController: _searchController.value,
      spokenOptions: spokenOptions,
      learningOptions: learningOptions,
      spokenLanguage: _spokenFilter,
      learningLanguage: _learningFilter,
      members: _isConnections && _searchTerm.value.isNotEmpty
          ? members.where((member) {
              final query = _searchTerm.value.toLowerCase();
              return [
                member.name,
                member.username,
                '@${member.username}',
                ?countryLabel(context, member.countryCode),
                ...member.nativeLanguages.map(
                  (code) => languageLabel(context, code),
                ),
                ...member.learningLanguages.map(
                  (code) => languageLabel(context, code),
                ),
              ].any((value) => value.toLowerCase().contains(query));
            }).toList()
          : members,
      imageOrigin: imageOrigin,
      isLoading: rootState.isLoading,
      isLoadingMore: isLoadingMore,
      error: rootState.hasError ? rootState.error : null,
      moreError: moreError,
      nextPage: nextPage,
      busyMemberIds: _membersBeingUpdated,
      newFollowerIds: newFollowerIds,
      scrollController: _scrollController,
      onSearch: _searchMembers,
      onClearSearch: _clearSearch,
      onSelectView: _selectView,
      onOpenFilters: () => _openFilters(spokenOptions, learningOptions),
      onSelectSpokenLanguage: _selectSpokenLanguage,
      onClearFilters: _clearFilters,
      onRemoveSpokenFilter: () => _setLanguageFilters(null, _learningFilter),
      onRemoveLearningFilter: () => _setLanguageFilters(_spokenFilter, null),
      onRefresh: _refresh,
      onRetry: _retry,
      onLoadMore: _loadMore,
      onOpenMatchInfo: () => _showMatchInfo(context),
      onOpenProfile: (member) {
        FocusScope.of(context).unfocus();
        context.push(
          '/people/${Uri.encodeComponent(member.id)}',
          extra: member,
        );
      },
      onToggleFollow: _toggleFollow,
      onOpenLiveNotifications: _openLiveNotifications,
      onBlock: _blockMember,
      onJoinRoom: _joinMemberRoom,
      onOpenProfileSetup: () => context.go('/profile'),
    );
  }

  String _pageTitle(BuildContext context) => switch (widget.list) {
    'following' || 'followers' => context.l.connections,
    _ => context.l.people,
  };

  List<LanguageOption> _optionsFor(
    List<String> codes, {
    required String? selected,
  }) {
    final options = <String>{...codes};
    if (selected != null) options.add(selected);
    return [
      for (final code in options)
        (code: code, label: languageLabel(context, code)),
    ];
  }

  void _compositionChanged() {
    final value = _searchController.value.value;
    final composing =
        value.isComposingRangeValid && !value.composing.isCollapsed;
    final committed = _wasComposing && !composing;
    _wasComposing = composing;
    if (composing) _searchDebounce?.cancel();
    if (committed) _searchMembers(value.text);
  }

  void _searchMembers(String _) {
    _searchDebounce?.cancel();
    final bounded = committedUtf16Input(
      _searchController.value,
      peopleSearchLimit,
    );
    if (bounded == null) return;
    if (_isConnections) {
      setState(() => _searchTerm.value = bounded.trim());
      return;
    }
    if (widget.list == 'matches' && _directoryView.value == 'explore') {
      _exploreDraft.value = bounded;
    }
    _searchDebounce = Timer(_searchDelay, () {
      if (!mounted || _wasComposing) return;
      final term = bounded.trim();
      if (term == _searchTerm.value) return;
      if (widget.list == 'matches' &&
          term.isNotEmpty &&
          _directoryView.value != 'explore') {
        _captureScrollOffset();
      }
      setState(() {
        if (widget.list == 'matches' && term.isNotEmpty) {
          _directoryView.value = 'explore';
          _exploreDraft.value = bounded;
        }
        _searchTerm.value = term;
        _nextPages.clear();
        _activeScrollOffset.value = 0;
        _restoreScrollAfterData = true;
      });
    });
  }

  void _clearSearch() {
    _searchController.value.clear();
    _searchMembers('');
  }

  void _selectView(String view) {
    if (view == _directoryView.value) return;
    _searchDebounce?.cancel();
    _captureScrollOffset();
    if (_isConnections) {
      setState(() {
        _directoryView.value = view;
        _restoreScrollAfterData = true;
      });
      return;
    }
    if (_directoryView.value == 'explore') {
      _exploreDraft.value =
          committedUtf16Input(_searchController.value, peopleSearchLimit) ??
          _exploreDraft.value;
    }
    setState(() {
      _directoryView.value = view;
      final text = view == 'explore' ? _exploreDraft.value : '';
      _searchController.value.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      final term = text.trim();
      if (view == 'explore' &&
          term.isNotEmpty &&
          _nextPages.any((page) => page.term != term)) {
        _nextPages.clear();
      }
      _searchTerm.value = term;
      _restoreScrollAfterData = true;
    });
  }

  void _selectSpokenLanguage(String? language) =>
      _setLanguageFilters(language, _learningFilter);

  void _clearFilters() => _setLanguageFilters(null, null);

  void _setLanguageFilters(String? spoken, String? learning) {
    if (_spokenFilter == spoken && _learningFilter == learning) return;
    _searchDebounce?.cancel();
    final term =
        committedUtf16Input(
          _searchController.value,
          peopleSearchLimit,
        )?.trim() ??
        _searchTerm.value;
    if (term.isNotEmpty && _directoryView.value != 'explore') {
      _captureScrollOffset();
    }
    setState(() {
      if (term.isNotEmpty) {
        _directoryView.value = 'explore';
        _searchTerm.value = term;
        _exploreDraft.value = term;
      }
      _spokenLanguageFilter.value = spoken ?? '';
      _learningLanguageFilter.value = learning ?? '';
      _pagesByMode.clear();
      _activeScrollOffset.value = 0;
      _restoreScrollAfterData = true;
    });
  }

  Future<void> _openFilters(
    List<LanguageOption> spokenOptions,
    List<LanguageOption> learningOptions,
  ) async {
    final selection = await showPeopleFilters(
      context,
      spokenOptions: spokenOptions,
      learningOptions: learningOptions,
      spokenLanguage: _spokenFilter,
      learningLanguage: _learningFilter,
    );
    if (!mounted || selection == null) return;
    _setLanguageFilters(selection.spokenLanguage, selection.learningLanguage);
  }

  Future<void> _refresh() async {
    setState(_nextPages.clear);
    try {
      await ref
          .refresh(memberPageProvider(_rootQuery).future)
          .then<void>((_) {});
    } catch (_) {
      // The watched provider displays the existing retry state.
    }
  }

  void _retry() {
    final queries = [_rootQuery, ..._nextPages];
    for (final query in queries) {
      ref.invalidate(memberPageProvider(query));
    }
  }

  void _loadMore(MemberQuery nextPage) {
    if (_nextPages.contains(nextPage)) return;
    setState(() => _nextPages.add(nextPage));
  }

  Future<void> _joinMemberRoom(MemberSummary member) async {
    final expectedRoom = member.liveRoomId;
    if (expectedRoom == null || !_membersBeingUpdated.add(member.id)) return;
    setState(() {});
    final client = ref.read(roomClientProvider);
    try {
      final roomId = await PresenceApi(client).confirmedRoom(member.id);
      if (!mounted || !identical(ref.read(roomClientProvider), client)) return;
      if (roomId != expectedRoom) {
        ref.invalidate(memberPagePresenceProvider);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l.roomUnavailable)));
        return;
      }
      await context.push('/room/${Uri.encodeComponent(expectedRoom)}');
    } catch (error) {
      if (mounted) {
        ref.invalidate(memberPagePresenceProvider);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              requestMessage(
                context,
                error,
                contextMessage: context.l.roomUnavailable,
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _membersBeingUpdated.remove(member.id));
    }
  }

  Future<void> _toggleFollow(MemberSummary member) async {
    if (!_membersBeingUpdated.add(member.id)) return;
    final target = !member.following;
    setState(() => _followingOverrides[member.id] = target);
    try {
      await ref
          .read(memberRelationshipActionsProvider)
          .setFollowing(member.id, target);
      if (mounted && !target) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l.unfollowedPersonSaved(member.name)),
            action: SnackBarAction(
              label: context.l.undo,
              onPressed: () => _toggleFollow(member.withFollowing(false)),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        setState(() => _followingOverrides[member.id] = member.following);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) {
        setState(() => _membersBeingUpdated.remove(member.id));
      }
    }
  }

  void _openLiveNotifications(MemberSummary member) {
    showLiveNotificationsSurface(
      context,
      (_) =>
          LiveNotificationsSheet(memberId: member.id, memberName: member.name),
    );
  }

  Future<void> _blockMember(MemberSummary member) async {
    if (_membersBeingUpdated.contains(member.id)) return;
    final client = ref.read(userClientProvider);
    final confirmed = await confirmAction(
      context,
      context.l.blockConfirm,
      description: context.l.blockEffect,
      action: context.l.block,
      isDestructive: true,
      icon: Icons.block,
    );
    bool current() {
      if (!mounted) return false;
      try {
        return identical(ref.read(userClientProvider), client);
      } catch (_) {
        return false;
      }
    }

    if (!confirmed || !current() || !_membersBeingUpdated.add(member.id)) {
      return;
    }
    setState(() => _blockedIds.add(member.id));
    try {
      await ref
          .read(memberRelationshipActionsProvider)
          .setBlocked(member.id, true);
      if (!mounted || !current()) return;
      ref.invalidate(blockedMembersProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l.blockedPersonSaved(member.name)),
          action: SnackBarAction(
            label: context.l.undo,
            onPressed: () => unawaited(_unblockMember(member)),
          ),
        ),
      );
    } catch (error) {
      if (mounted && current()) {
        setState(() => _blockedIds.remove(member.id));
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _membersBeingUpdated.remove(member.id));
    }
  }

  Future<void> _unblockMember(MemberSummary member) async {
    if (!_membersBeingUpdated.add(member.id)) return;
    setState(() => _blockedIds.remove(member.id));
    try {
      await ref
          .read(memberRelationshipActionsProvider)
          .setBlocked(member.id, false);
      if (mounted) ref.invalidate(blockedMembersProvider);
    } catch (error) {
      if (mounted) {
        setState(() => _blockedIds.add(member.id));
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _membersBeingUpdated.remove(member.id));
    }
  }

  Future<void> _showMatchInfo(BuildContext context) => showAdaptiveDialog<void>(
    context: context,
    builder: (context) {
      final apple = switch (Theme.of(context).platform) {
        TargetPlatform.iOS || TargetPlatform.macOS => true,
        _ => false,
      };
      return AlertDialog.adaptive(
        title: Text(context.l.partnerMatchInfoTitle),
        content: Text(context.l.partnerMatchInfo),
        scrollable: true,
        actions: [
          if (apple)
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l.close),
            )
          else
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(context.l.close),
            ),
        ],
      );
    },
  );
}
