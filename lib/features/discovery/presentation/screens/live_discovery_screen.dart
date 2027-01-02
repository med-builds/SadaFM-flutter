import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart' show ScrollDirection;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';
import 'package:sadafm_mobile/features/discovery/models/daily_conversation_prompt.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/discovery_language_filters.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/live_discovery_view.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/create_room_sheet.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

class LiveDiscoveryScreen extends ConsumerStatefulWidget {
  const LiveDiscoveryScreen({super.key});

  @override
  ConsumerState<LiveDiscoveryScreen> createState() => _DiscoveryState();
}

class _DiscoveryState extends ConsumerState<LiveDiscoveryScreen>
    with RestorationMixin {
  final RestorableStringN _selectedLanguage = RestorableStringN(null);
  final RestorableBool _languageChosen = RestorableBool(false);
  final RestorableDouble _scrollOffset = RestorableDouble(0);
  final RestorableInt _promptRotation = RestorableInt(0);
  final RestorableString _promptDate = RestorableString('');
  int _rotationFor(DateTime now) =>
      _promptDate.value == now.toIso8601String().split('T').first
      ? _promptRotation.value
      : 0;
  final RestorableBool _forYouOnly = RestorableBool(false);
  final RestorableTextEditingController _search =
      RestorableTextEditingController();
  // First-page directory cache (JSON + saved-at timestamp) surviving
  // process death via restoration; no shared_preferences dependency exists.
  final RestorableString _cachedFirstPage = RestorableString('');
  DateTime? _staleCacheSince;
  List<ListedRoom> _displayed = const [];
  List<ListedRoom>? _scrollingRooms;
  Set<String> _displayedRecommendedIds = const {};
  Set<String> _scrollingRecommendedIds = const {};
  bool _userScrolling = false;
  bool _creatingRoom = false;
  Timer? _pollExpiryTimer;
  int? _nextPollExpiry;
  final ScrollController _scrollController = ScrollController();
  static const _roomPageSize = 20;
  final Map<String, ListedRoom> _rooms = {};
  LiveDirectoryUpdate? _lastLiveUpdate;
  bool _restNeedsRefresh = false, _manualStreamRestart = false;
  int _snapshotRevision = 0;
  final List<String> _pinnedRoomOrder = [];
  final Set<String> _hiddenRoomIds = {};
  int _loadGeneration = 0;
  int _languageSyncRevision = 0;
  bool _languageSyncPending = false;
  bool _discoveryInitialized = false;
  bool _loading = false, _loadingMore = false, _hasNextPage = false;
  bool _restoreScrollAfterLoad = false;
  String? _joiningRoomId;
  // Less-effort Rooms: remembered scope/sort/searches/last room, locally.
  static const _prefsKey = 'rooms-discovery-preferences-v1';
  bool _scopeChosen = false;
  String _sort = 'best'; // 'best' | 'active'
  List<String> _searchHistory = const [];
  String? _lastRoomId;
  final Set<String> _knownRoomIds = {};
  final Set<String> _newRoomIds = {};
  String? _featuredRoomId;
  String? _afterCreatedAt, _afterId;
  Object? _loadError;
  Object? _loadMoreError;

  @override
  String? get restorationId => 'live_discovery';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_selectedLanguage, 'selected_language');
    registerForRestoration(_languageChosen, 'language_chosen');
    registerForRestoration(_scrollOffset, 'scroll_offset');
    registerForRestoration(_promptRotation, 'prompt_rotation');
    registerForRestoration(_promptDate, 'prompt_date');
    registerForRestoration(_forYouOnly, 'for_you_only');
    registerForRestoration(_search, 'room_search');
    registerForRestoration(_cachedFirstPage, 'cached_first_page');
    _restoreScrollAfterLoad = _scrollOffset.value > 0;
    if (_rooms.isEmpty) _applyCachedFirstPage(_selectedLanguage.value);
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_captureScrollOffset);
    _loadLocalPreferences();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initializeDiscovery();
    });
  }

  void _loadLocalPreferences() {
    try {
      final raw = ref.read(localStoreProvider).readSync(_prefsKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['forYou'] is bool) {
        _forYouOnly.value = decoded['forYou'] as bool;
        _scopeChosen = true;
      }
      if (decoded['sort'] == 'active' || decoded['sort'] == 'best') {
        _sort = decoded['sort'] as String;
      }
      if (decoded['searchHistory'] is List) {
        _searchHistory = (decoded['searchHistory'] as List)
            .whereType<String>()
            .take(5)
            .toList();
      }
      if (decoded['lastRoomId'] is String) {
        _lastRoomId = decoded['lastRoomId'] as String;
      }
      // Language itself is remembered server-side via account preferences;
      // local copy only seeds before that resolves.
      if (decoded['language'] is String && !_languageChosen.value) {
        _selectedLanguage.value = decoded['language'] as String;
      }
    } catch (_) {
      // Best-effort local memory; defaults apply.
    }
  }

  void _saveLocalPreferences() {
    unawaited(
      ref
          .read(localStoreProvider)
          .write(
            _prefsKey,
            jsonEncode({
              'forYou': _forYouOnly.value,
              'sort': _sort,
              'searchHistory': _searchHistory,
              'lastRoomId': _lastRoomId,
              'language': _selectedLanguage.value,
            }),
          ),
    );
  }

  void _rememberSearch(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    setState(() {
      _searchHistory = [
        query,
        ..._searchHistory.where(
          (entry) => entry.toLowerCase() != query.toLowerCase(),
        ),
      ].take(5).toList();
    });
    _saveLocalPreferences();
  }

  @override
  void dispose() {
    _selectedLanguage.dispose();
    _languageChosen.dispose();
    _scrollOffset.dispose();
    _promptRotation.dispose();
    _promptDate.dispose();
    _forYouOnly.dispose();
    _search.dispose();
    _cachedFirstPage.dispose();
    _pollExpiryTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initializeDiscovery() async {
    final generation = _loadGeneration;
    List<String>? accountLanguages;
    try {
      accountLanguages = (await ref.read(accountPreferencesProvider.future))
          .roomLanguages;
    } catch (_) {
      // A missing/unavailable account preference never blocks discovery.
    }
    if (!mounted) return;
    _discoveryInitialized = true;
    if (generation != _loadGeneration) return;

    if (accountLanguages != null && !_languageSyncPending) {
      final language = _accountLanguage(accountLanguages);
      if (_selectedLanguage.value != language) {
        _scrollOffset.value = 0;
        _restoreScrollAfterLoad = false;
      }
      if (_selectedLanguage.value != language) _promptRotation.value = 0;
      _selectedLanguage.value = language;
      _languageChosen.value = true;
    }
    if (!_scopeChosen) {
      // For you is the default when the user has preferred languages;
      // an explicit remembered scope always wins.
      try {
        final profile = await ref.read(memberProfileProvider.future);
        if (!mounted || generation != _loadGeneration) return;
        if (!_languageChosen.value) _applyProfileDefault(profile);
        if (profile != null && profile.learning.isNotEmpty) {
          setState(() => _forYouOnly.value = true);
        }
      } catch (_) {
        if (!mounted) return;
        _languageChosen.value = true;
      }
    } else if (!_languageChosen.value) {
      try {
        final profile = await ref.read(memberProfileProvider.future);
        if (!mounted || generation != _loadGeneration) return;
        _applyProfileDefault(profile);
      } catch (_) {
        if (!mounted) return;
        _languageChosen.value = true;
      }
    }
    if (mounted && generation == _loadGeneration) await _loadRooms();
  }

  // The web client stores one filter in the list. Empty means All.
  String? _accountLanguage(List<String> languages) => languages
      .map((code) => baseLanguageCode(code.replaceAll('_', '-')))
      .where(languageByCode.containsKey)
      .firstOrNull;

  Future<void> _syncLanguage(String? language) async {
    final revision = ++_languageSyncRevision;
    _languageSyncPending = true;
    try {
      final status = await ref.read(accountPreferencesProvider.future);
      if (!mounted ||
          revision != _languageSyncRevision ||
          status.roomLanguages == null) {
        return;
      }
      await ref
          .read(accountPreferencesProvider.notifier)
          .saveRoomLanguage(language);
    } catch (_) {
      if (!mounted || revision != _languageSyncRevision) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(context.l.roomLanguageSyncFailed),
            action: SnackBarAction(
              label: context.l.tryAgain,
              onPressed: () {
                if (mounted && revision == _languageSyncRevision) {
                  unawaited(_syncLanguage(language));
                }
              },
            ),
          ),
        );
    } finally {
      if (mounted && revision == _languageSyncRevision) {
        _languageSyncPending = false;
      }
    }
  }

  void _applyProfileDefault(MemberProfile? profile) {
    if (profile == null || _languageChosen.value) return;
    final preferred = profile.learning.firstOrNull ?? profile.nativeLanguage;
    _selectedLanguage.value = preferred;
    _languageChosen.value = true;
  }

  /// Renders the cached first page for [language] as explicitly stale
  /// while the fresh page loads. Returns false when no usable cache exists.
  bool _applyCachedFirstPage(String? language) {
    try {
      final raw = _cachedFirstPage.value;
      if (raw.isEmpty) return false;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic> ||
          decoded['language'] != language ||
          decoded['rooms'] is! List) {
        return false;
      }
      final savedAt = DateTime.tryParse(decoded['savedAt'] as String? ?? '');
      final rooms = (decoded['rooms'] as List)
          .whereType<Map<String, dynamic>>()
          .map(ListedRoom.fromJson)
          .toList();
      if (savedAt == null || rooms.isEmpty) return false;
      _rooms
        ..clear()
        ..addEntries(rooms.map((room) => MapEntry(room.id, room)));
      _staleCacheSince = savedAt;
      return true;
    } catch (_) {
      return false;
    }
  }

  void _storeCachedFirstPage(String? language, List<ListedRoom> rooms) {
    _cachedFirstPage.value = jsonEncode({
      'savedAt': DateTime.now().toIso8601String(),
      'language': language,
      'rooms': rooms.take(_roomPageSize).map((room) => room.toJson()).toList(),
    });
  }

  // HIG: search is always visible under the Rooms large title, so the
  // query is simply the field's current text (restored across process
  // death with the controller).
  String get _query => _search.value.text.trim().toLowerCase();

  void _searchChanged() {
    setState(() => _scrollingRooms = null);
    if (_query.isEmpty) _loadNextPageIfNeeded();
  }

  void _setDiscoveryMode(bool forYou) {
    if (_forYouOnly.value == forYou && _scopeChosen) return;
    _scopeChosen = true;
    setState(() {
      _forYouOnly.value = forYou;
      _scrollingRooms = null;
      _restoreScrollAfterLoad = false;
    });
    // Never silently drop the language filter: both stay visible and the
    // clear-filters row is the explicit way out.
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _saveLocalPreferences();
    _loadNextPageIfNeeded();
  }

  void _setSort(String sort) {
    if (_sort == sort) return;
    setState(() {
      _sort = sort;
      _scrollingRooms = null;
    });
    _saveLocalPreferences();
  }

  void _onBrowsingScroll(UserScrollNotification notice) {
    if (notice.depth != 0) return;
    _userScrolling = notice.direction != ScrollDirection.idle;
    if (_userScrolling) {
      if (_displayed.isNotEmpty && _scrollingRooms == null) {
        _scrollingRooms = _displayed;
        _scrollingRecommendedIds = _displayedRecommendedIds;
      }
    } else if (_scrollingRooms != null) {
      // Scroll notifications are delivered after layout.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _userScrolling || _scrollingRooms == null) return;
        setState(() => _scrollingRooms = null);
        _loadNextPageIfNeeded();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  void _captureScrollOffset() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    if (!_restoreScrollAfterLoad) _scrollOffset.value = position.pixels;
    if (_scrollingRooms == null && position.extentAfter < 520) {
      unawaited(_loadNextPage());
    }
  }

  void _restoreScrollOffsetAfterLoad() {
    if (!_restoreScrollAfterLoad) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final position = _scrollController.position;
      if (_scrollOffset.value > position.maxScrollExtent && _hasNextPage) {
        position.jumpTo(position.maxScrollExtent);
        unawaited(_loadNextPage());
        return;
      }
      _scrollController.jumpTo(
        _scrollOffset.value
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
      );
      _restoreScrollAfterLoad = false;
      _loadNextPageIfNeeded();
    });
  }

  void _loadNextPageIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scrollController.hasClients ||
          _restoreScrollAfterLoad ||
          _scrollingRooms != null ||
          _loadMoreError != null ||
          _scrollController.position.extentAfter >= 520) {
        return;
      }
      unawaited(_loadNextPage());
    });
  }

  void _selectLanguage(String? language, {bool sync = true}) {
    if (_selectedLanguage.value == language && _languageChosen.value) {
      if (sync) unawaited(_syncLanguage(language));
      return;
    }
    setState(() {
      if (_selectedLanguage.value != language) _promptRotation.value = 0;
      _selectedLanguage.value = language;
      _languageChosen.value = true;
      _scrollingRooms = null;
      // Keep For-you as the user left it; clearing is explicit.
      _scrollOffset.value = 0;
      _restoreScrollAfterLoad = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    unawaited(_loadRooms());
    _saveLocalPreferences();
    if (sync) unawaited(_syncLanguage(language));
  }

  void _clearFilters() {
    final reload = _selectedLanguage.value != null;
    setState(() {
      _hiddenRoomIds.clear();
      _forYouOnly.value = false;
      _search.value.clear();
      _scrollingRooms = null;
      if (_selectedLanguage.value != null) _promptRotation.value = 0;
      _selectedLanguage.value = null;
      _languageChosen.value = true;
      _scopeChosen = true;
      _scrollOffset.value = 0;
      _restoreScrollAfterLoad = false;
    });
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
    _saveLocalPreferences();
    if (reload) unawaited(_loadRooms());
    unawaited(_syncLanguage(null));
  }

  Future<void> _loadRooms({
    bool retainResults = false,
    bool refreshStream = false,
    int pageSize = _roomPageSize,
  }) async {
    final generation = ++_loadGeneration;
    final snapshotRevision = _snapshotRevision;
    final language = _selectedLanguage.value;
    setState(() {
      _loading = true;
      _loadingMore = false;
      _loadError = null;
      _loadMoreError = null;
      if (!retainResults) {
        _rooms.clear();
        _hasNextPage = false;
        _afterCreatedAt = null;
        _afterId = null;
        _staleCacheSince = null;
        _applyCachedFirstPage(language);
      }
    });
    try {
      final page = await ref
          .read(roomDirectoryPageLoaderProvider)
          .load(language: language, size: pageSize);
      if (!mounted || generation != _loadGeneration) return;
      final closed = ref
          .read(liveDirectoryProvider(null))
          .asData
          ?.value
          .closedRoomIds;
      if (refreshStream) {
        _manualStreamRestart = true;
        ref.invalidate(liveDirectoryProvider(null));
      }
      _storeCachedFirstPage(language, page.rooms);
      setState(() {
        _staleCacheSince = null;
        // A REST request already in flight when a new live snapshot arrived
        // cannot certify the recovered directory.
        _restNeedsRefresh = snapshotRevision != _snapshotRevision;
        _rooms.clear();
        _rooms.addEntries(
          page.rooms
              .where((room) => !(closed?.contains(room.id) ?? false))
              .map((room) => MapEntry(room.id, room)),
        );
        _hasNextPage = page.hasNext;
        _afterCreatedAt = page.afterCreatedAt;
        _afterId = page.afterId;
      });
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadError = error);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loading = false);
        _restoreScrollOffsetAfterLoad();
        _loadNextPageIfNeeded();
      }
    }
  }

  Future<void> _loadNextPage({bool retry = false}) async {
    final afterCreatedAt = _afterCreatedAt;
    final afterId = _afterId;
    if (_query.isNotEmpty ||
        _loading ||
        _loadingMore ||
        _restNeedsRefresh ||
        (_loadMoreError != null && !retry) ||
        !_hasNextPage ||
        afterCreatedAt == null ||
        afterId == null) {
      return;
    }
    final generation = _loadGeneration;
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await ref
          .read(roomDirectoryPageLoaderProvider)
          .load(
            language: _selectedLanguage.value,
            size: _roomPageSize,
            afterCreatedAt: afterCreatedAt,
            afterId: afterId,
          );
      if (!mounted || generation != _loadGeneration) return;
      if (page.hasNext &&
          page.afterCreatedAt == afterCreatedAt &&
          page.afterId == afterId) {
        throw const FormatException('Room feed cursor did not advance');
      }
      final closed =
          ref.read(liveDirectoryProvider(null)).asData?.value.closedRoomIds ??
          _lastLiveUpdate?.closedRoomIds ??
          const <String>{};
      setState(() {
        _rooms.addEntries(
          page.rooms
              .where((room) => !closed.contains(room.id))
              .map((room) => MapEntry(room.id, room)),
        );
        _hasNextPage = page.hasNext;
        _afterCreatedAt = page.afterCreatedAt;
        _afterId = page.afterId;
      });
    } catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadMoreError = error);
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() => _loadingMore = false);
        _restoreScrollOffsetAfterLoad();
        _loadNextPageIfNeeded();
      }
    }
  }

  void _retryRooms() {
    if (_loading) return;
    _manualStreamRestart = true;
    _restNeedsRefresh = _lastLiveUpdate != null;
    ref.invalidate(liveDirectoryProvider(null));
    unawaited(_loadRooms(retainResults: _rooms.isNotEmpty));
  }

  void _onDirectoryUpdate(AsyncValue<LiveDirectoryUpdate> next) {
    if (next.isLoading || next.hasError) {
      if (next.hasError) _manualStreamRestart = false;
      if (_lastLiveUpdate != null && !_manualStreamRestart) {
        _restNeedsRefresh = true;
      }
      return;
    }
    final update = next.asData?.value;
    if (update == null) return;
    // New rooms while scrolled: pill, never shift the list under a finger.
    final incomingIds = update.rooms.map((room) => room.id).toSet();
    if (_knownRoomIds.isEmpty) {
      _knownRoomIds.addAll(incomingIds);
    } else {
      final scrolled =
          _scrollController.hasClients && _scrollController.offset > 240;
      final fresh = incomingIds.difference(_knownRoomIds);
      _knownRoomIds.addAll(incomingIds);
      _newRoomIds.removeWhere((id) => !incomingIds.contains(id));
      if (scrolled && fresh.isNotEmpty) {
        setState(() => _newRoomIds.addAll(fresh));
      }
    }
    for (final id in update.closedRoomIds) {
      _rooms.remove(id);
    }
    final manual = _manualStreamRestart;
    _manualStreamRestart = false;
    if (!update.isSnapshot || _lastLiveUpdate == null || manual) return;

    // The stream snapshot is capped at 100 rooms. Absence from it is not
    // proof of closure. Reconcile loaded pages once, keeping confirmed live
    // cards usable and all older REST-only cards unconfirmed in the meantime.
    _restNeedsRefresh = true;
    _snapshotRevision++;
    final generation = _loadGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_restNeedsRefresh || generation != _loadGeneration) {
        return;
      }
      final size = _rooms.length.clamp(_roomPageSize, 100).toInt();
      if (_rooms.length > 100 &&
          _query.isEmpty &&
          _scrollController.hasClients) {
        _scrollOffset.value = _scrollController.offset;
        _restoreScrollAfterLoad = _scrollOffset.value > 0;
      }
      unawaited(_loadRooms(retainResults: true, pageSize: size));
    });
  }

  void _rotatePrompt() => setState(() {
    final now = DateTime.now();
    _promptRotation.value = _rotationFor(now) + 1;
    _promptDate.value = now.toIso8601String().split('T').first;
  });

  Future<void> _openRoom(ListedRoom room) async {
    if (_joiningRoomId != null) return;
    final latest = ref.read(liveDirectoryProvider(null));
    final current = ref.read(liveVoiceProvider).roomId == room.id;
    if (!current) {
      if (latest.asData?.value.closedRoomIds.contains(room.id) ?? false) return;
      if (latest.isLoading ||
          latest.hasError ||
          (_restNeedsRefresh &&
              !(latest.asData?.value.rooms.any((r) => r.id == room.id) ??
                  false))) {
        _retryRooms();
        return;
      }
    }
    setState(() => _joiningRoomId = room.id);
    _lastRoomId = room.id;
    _saveLocalPreferences();
    try {
      // One tap joins directly (mic muted, listening first); details are
      // on long-press / Room details peek, never a gate.
      await context.push('/room/${Uri.encodeComponent(room.id)}');
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(requestMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _joiningRoomId = null);
    }
  }

  void _cancelJoin() {
    // Join is one tap now; cancel only clears the card spinner state.
    if (mounted) setState(() => _joiningRoomId = null);
  }

  Future<void> _createRoom({
    String? title,
    String? language,
    bool allowRoomSwitch = false,
  }) async {
    if (_creatingRoom || ref.read(liveVoiceProvider).busy) return;
    setState(() => _creatingRoom = true);
    try {
      final id = await showCreateRoomSheet(
        context,
        initialTitle: title,
        initialLanguage: language ?? _selectedLanguage.value,
        allowRoomSwitch: allowRoomSwitch,
      );
      if (id != null && mounted) {
        _lastRoomId = id;
        _saveLocalPreferences();
        unawaited(context.push<void>('/room/${Uri.encodeComponent(id)}'));
      }
    } finally {
      if (mounted) setState(() => _creatingRoom = false);
    }
  }

  Future<void> _openLanguagePicker() {
    final profile = ref.read(memberProfileProvider).asData?.value;
    return showDiscoveryLanguagePicker(
      context,
      selectedLanguage: _selectedLanguage.value,
      preferredLanguages: [...?profile?.learning, ...?profile?.nativeLanguages],
      onSelected: _selectLanguage,
    );
  }

  void _togglePin(String roomId) {
    setState(() {
      _scrollingRooms = null;
      if (_pinnedRoomOrder.remove(roomId)) return;
      _pinnedRoomOrder.insert(0, roomId);
    });
  }

  void _hideRoom(String roomId) {
    setState(() {
      _scrollingRooms = null;
      _hiddenRoomIds.add(roomId);
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l.roomHidden),
          action: SnackBarAction(
            label: context.l.undo,
            onPressed: () {
              if (mounted) setState(() => _hiddenRoomIds.remove(roomId));
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(accountPreferencesProvider, (previous, next) {
      if (!_discoveryInitialized || _languageSyncPending || next.isLoading) {
        return;
      }
      final languages = next.asData?.value.roomLanguages;
      if (languages == null) return;
      final language = _accountLanguage(languages);
      final oldLanguages = previous?.asData?.value.roomLanguages;
      if (oldLanguages != null && _accountLanguage(oldLanguages) == language) {
        return;
      }
      if (_selectedLanguage.value != language) {
        _selectLanguage(language, sync: false);
      }
    });
    final language = _selectedLanguage.value;
    final directory = liveDirectoryProvider(null);
    final liveDirectory = ref.watch(directory);
    ref.listen(directory, (_, next) => _onDirectoryUpdate(next));
    final voice = ref.watch(liveVoiceProvider);
    final imageOrigin = Uri.parse(ref.watch(configurationProvider).userOrigin);
    final profile = ref.watch(memberProfileProvider).asData?.value;
    final relationships = ref.watch(memberRelationshipChangesProvider);
    final followedHosts = {
      for (final entry in relationships.entries)
        if (entry.value.following) entry.key,
    };
    final promptLanguage =
        language ??
        profile?.learning.firstOrNull ??
        profile?.nativeLanguage ??
        Localizations.localeOf(context).languageCode;
    final now = DateTime.now();
    final rotation = _rotationFor(now);
    final serverPrompt = profile?.dailyDiscovery?.forLanguage(
      promptLanguage,
      now,
      rotation: rotation,
    );
    final prompt = serverPrompt != null
        ? DailyConversationPrompt.fromDiscovery(serverPrompt)
        : DailyConversationPrompt.forLanguage(
            promptLanguage,
            now: now,
            interests: profile?.details.interests ?? const [],
            learningObjectives: profile?.details.learningObjectives ?? const [],
            rotation: rotation,
          );

    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) {
        // Keep cached cards readable during a disconnect, without presenting
        // their participation or activity as current.
        final freshUpdate = liveDirectory.isLoading || liveDirectory.hasError
            ? null
            : liveDirectory.asData?.value;
        if (freshUpdate != null) _lastLiveUpdate = freshUpdate;
        final liveUpdate = freshUpdate ?? _lastLiveUpdate;
        final roomsById = <String, ListedRoom>{
          for (final room in _rooms.values)
            if (!(liveUpdate?.closedRoomIds.contains(room.id) ?? false))
              room.id: room.withLiveStats(
                count: liveUpdate?.participantCounts[room.id] ?? room.count,
                speakerProfiles: liveUpdate?.speakerProfiles[room.id],
                handRaiseCount: liveUpdate?.handRaiseCounts[room.id],
              ),
        };
        for (final room in liveUpdate?.rooms ?? const <ListedRoom>[]) {
          if (language != null && room.language != language) continue;
          roomsById[room.id] = room.withEngagement(
            roomsById[room.id]?.engagement,
          );
        }

        final allRooms = roomsById.values.toList();
        final feedOrder = {
          for (var index = 0; index < allRooms.length; index++)
            allRooms[index].id: index,
        };
        allRooms.sort((left, right) {
          int order(ListedRoom room) {
            final pinIndex = _pinnedRoomOrder.indexOf(room.id);
            return pinIndex < 0
                ? _pinnedRoomOrder.length + (feedOrder[room.id] ?? 0)
                : pinIndex;
          }

          return order(left).compareTo(order(right));
        });
        final learningLanguages = profile?.learning.toSet() ?? const <String>{};
        // Best-match (default) / most-active ordering; pinned stay first,
        // ties keep feed order. Scoring: roomBestMatchScore.
        int compareRooms(ListedRoom a, ListedRoom b) {
          final aPinned = _pinnedRoomOrder.contains(a.id);
          final bPinned = _pinnedRoomOrder.contains(b.id);
          if (aPinned != bPinned) return aPinned ? -1 : 1;
          if (aPinned && bPinned) {
            return _pinnedRoomOrder
                .indexOf(a.id)
                .compareTo(_pinnedRoomOrder.indexOf(b.id));
          }
          final byScore = _sort == 'active'
              ? b.count.compareTo(a.count)
              : roomBestMatchScore(
                  b,
                  learningLanguages: learningLanguages,
                  followedHosts: followedHosts,
                ).compareTo(
                  roomBestMatchScore(
                    a,
                    learningLanguages: learningLanguages,
                    followedHosts: followedHosts,
                  ),
                );
          return byScore != 0
              ? byScore
              : (feedOrder[a.id] ?? 0).compareTo(feedOrder[b.id] ?? 0);
        }

        allRooms.sort(compareRooms);
        final forYou = _forYouOnly.value && learningLanguages.isNotEmpty;
        final query = _query;
        final unhidden = allRooms
            .where((room) => !_hiddenRoomIds.contains(room.id))
            .toList();
        bool matches(ListedRoom room) {
          // For you ranks best matches first; it never hides rooms, so a
          // quiet preferred language cannot strand the user on empty.
          if (query.isEmpty) return true;
          return [
            room.title,
            room.topic,
            room.host ?? '',
            languageLabel(context, room.language),
            room.language,
          ].join(' ').toLowerCase().contains(query);
        }

        final frozen = _scrollingRooms;
        final visibleRooms = frozen == null
            ? unhidden.where(matches).toList()
            : [
                for (final room in frozen)
                  if (!_hiddenRoomIds.contains(room.id))
                    roomsById[room.id] ?? room,
              ];
        final endedRoomIds = liveUpdate?.closedRoomIds ?? const <String>{};
        final unlistedRoomIds = {
          for (final room in visibleRooms)
            if (!roomsById.containsKey(room.id)) room.id,
        };
        final preferredIds = frozen != null
            ? _scrollingRecommendedIds
            : {
                for (final room in visibleRooms)
                  if (learningLanguages.contains(room.language) ||
                      followedHosts.contains(room.hostId))
                    room.id,
              };
        final recommendedRooms = visibleRooms
            .where((room) => preferredIds.contains(room.id))
            .toList();
        final recommendedIds = recommendedRooms.map((room) => room.id).toSet();
        final otherRooms = visibleRooms
            .where((room) => !recommendedIds.contains(room.id))
            .toList();
        _displayed = [...recommendedRooms, ...otherRooms];
        _displayedRecommendedIds = preferredIds;
        final availabilityUnknown = freshUpdate == null;
        _schedulePollExpiry(
          availabilityUnknown ? const [] : _displayed,
          now.millisecondsSinceEpoch,
        );
        final canStartRoom =
            voice.roomId == null && !voice.busy && _joiningRoomId == null;
        // Keep one verified recommendation stable while it stays eligible.
        // A cached REST row is never enough to advertise a featured live room.
        final liveIds =
            freshUpdate?.rooms.map((room) => room.id).toSet() ?? const {};
        final eligible = [
          for (final room in recommendedRooms)
            if (liveIds.contains(room.id)) room,
        ];
        final featured = voice.roomId != null || query.isNotEmpty
            ? null
            : eligible
                      .where((room) => room.id == _featuredRoomId)
                      .firstOrNull ??
                  (_scrollingRooms == null
                      ? eligible
                                .where(
                                  (room) => followedHosts.contains(room.hostId),
                                )
                                .firstOrNull ??
                            eligible.firstOrNull
                      : null);
        _featuredRoomId = featured?.id;
        // Continue strip: current room, else last joined room still live,
        // else a followed host's room. One tap back, no searching.
        final continueRoom =
            roomsById[voice.roomId] ??
            roomsById[_lastRoomId] ??
            visibleRooms
                .where((room) => followedHosts.contains(room.hostId))
                .firstOrNull;
        final preferences = ref.watch(accountPreferencesProvider).asData?.value;

        return LiveDiscoveryView(
          scrollController: _scrollController,
          quickLanguages: _quickLanguages(profile, unhidden, language),
          onBrowsingScroll: _onBrowsingScroll,
          forYouOnly: forYou,
          onDiscoveryModeChanged: _setDiscoveryMode,
          searchController: _search.value,
          onSearchChanged: _searchChanged,
          hasQuery: query.isNotEmpty,
          endedRoomIds: endedRoomIds,
          unlistedRoomIds: unlistedRoomIds,
          unconfirmedRoomIds: {
            if (_restNeedsRefresh)
              for (final room in visibleRooms)
                if (!liveIds.contains(room.id)) room.id,
          },
          preferredLanguages: learningLanguages,
          followedHosts: followedHosts,
          selectedLanguage: language,
          prompt: prompt,
          featuredRoom: featured?.id == continueRoom?.id ? null : featured,
          continueRoom: continueRoom,
          sort: _sort,
          onSortChanged: _setSort,
          searchHistory: _searchHistory,
          onSearchSubmitted: _rememberSearch,
          newRoomCount: _newRoomIds.length,
          onShowNewRooms: () {
            setState(() {
              _newRoomIds.clear();
              _scrollingRooms = null;
            });
            if (_scrollController.hasClients) {
              _scrollController.animateTo(
                0,
                duration: SadaMotion.duration(context, SadaMotion.standard),
                curve: SadaMotion.spatialCurve,
              );
            }
          },
          notifyEnabled: preferences?.hostWentLive,
          onNotifyMe: preferences == null
              ? null
              : () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final savedLabel = context.l.settingsSaved;
                  try {
                    await ref
                        .read(accountPreferencesProvider.notifier)
                        .savePreferences(
                          notification: 'hostWentLive',
                          enabled: true,
                        );
                    if (mounted) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(savedLabel)),
                      );
                    }
                  } catch (error) {
                    if (!context.mounted) return;
                    messenger.showSnackBar(
                      SnackBar(content: Text(requestMessage(context, error))),
                    );
                  }
                },
          // Featured room is shown once, in the banner, not again in the list.
          recommendedRooms: [
            for (final room in recommendedRooms)
              if (room.id != featured?.id) room,
          ],
          otherRooms: otherRooms,
          hasRooms: visibleRooms.isNotEmpty,
          nowMillis: now.millisecondsSinceEpoch,
          hasHiddenRooms: allRooms.isNotEmpty && unhidden.isEmpty,
          loading: _loading,
          staleCacheSince: _staleCacheSince,
          loadingMore: _loadingMore,
          liveDirectoryLoading: liveDirectory.isLoading && _rooms.isEmpty,
          liveDirectoryError: liveDirectory.hasError
              ? liveDirectory.error
              : null,
          loadError: _loadError,
          loadMoreError: _loadMoreError,
          canStartRoom: canStartRoom,
          currentRoomId: voice.roomId,
          confirmedRoomId: voice.joined?.room.id,
          joiningRoomId: _joiningRoomId,
          availabilityUnknown: availabilityUnknown,
          pinnedRoomIds: _pinnedRoomOrder.toSet(),
          imageOrigin: imageOrigin,
          onSelectLanguage: _selectLanguage,
          onClearFilters: _clearFilters,
          onOpenLanguagePicker: _openLanguagePicker,
          onRetryRooms: _retryRooms,
          onLoadMore: () => _loadNextPage(retry: true),
          onRefresh: () =>
              _loadRooms(retainResults: _rooms.isNotEmpty, refreshStream: true),
          onCreateRoom: voice.busy || _creatingRoom || _joiningRoomId != null
              ? null
              : () => _createRoom(allowRoomSwitch: true),
          onStartPrompt: () => _createRoom(
            title: prompt.discoveryCard?.creationTitle ?? prompt.topic,
            language: prompt.practiceLanguage,
          ),
          onRotatePrompt: _rotatePrompt,
          onOpenRoom: _openRoom,
          onCancelJoin: _cancelJoin,
          onOpenProfile: (userId) =>
              context.push('/people/${Uri.encodeComponent(userId)}'),
          onTogglePin: _togglePin,
          onHideRoom: _hideRoom,
        );
      },
    );
  }

  void _schedulePollExpiry(List<ListedRoom> rooms, int nowMillis) {
    int? nearest;
    for (final room in rooms) {
      final summary = room.engagement;
      if (summary == null || !summary.hasOpenPoll(nowMillis)) continue;
      final endsAt = summary.pollEndsAtMillis;
      if (endsAt != null && (nearest == null || endsAt < nearest)) {
        nearest = endsAt;
      }
    }
    if (_nextPollExpiry == nearest) return;
    _pollExpiryTimer?.cancel();
    _nextPollExpiry = nearest;
    if (nearest == null) return;
    _pollExpiryTimer = Timer(Duration(milliseconds: nearest - nowMillis), () {
      _nextPollExpiry = null;
      if (mounted) setState(() {});
    });
  }

  List<String> _quickLanguages(
    MemberProfile? profile,
    List<ListedRoom> rooms,
    String? selected,
  ) {
    final roomLanguages = rooms.map((room) => room.language).toSet().toList()
      ..sort();
    final candidates = <String>[
      ...?profile?.learning,
      ?selected,
      'en',
      'es',
      'fr',
      'ar',
      'ja',
      'de',
      ...roomLanguages,
    ];
    return candidates.toSet().take(6).toList();
  }
}
