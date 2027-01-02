import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/discovery/models/daily_conversation_prompt.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/daily_conversation_card.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/discovery_language_filters.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/room_discovery_card.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

class LiveDiscoveryView extends StatelessWidget {
  const LiveDiscoveryView({
    required this.scrollController,
    required this.quickLanguages,
    required this.onBrowsingScroll,
    required this.searchController,
    required this.onSearchChanged,
    required this.hasQuery,
    required this.endedRoomIds,
    required this.unlistedRoomIds,
    this.unconfirmedRoomIds = const {},
    required this.preferredLanguages,
    required this.followedHosts,
    required this.selectedLanguage,
    required this.prompt,
    required this.recommendedRooms,
    required this.otherRooms,
    required this.hasRooms,
    required this.nowMillis,
    required this.hasHiddenRooms,
    required this.loading,
    this.staleCacheSince,
    required this.loadingMore,
    required this.liveDirectoryLoading,
    required this.liveDirectoryError,
    required this.loadError,
    required this.loadMoreError,
    required this.canStartRoom,
    required this.currentRoomId,
    required this.confirmedRoomId,
    required this.joiningRoomId,
    required this.availabilityUnknown,
    required this.pinnedRoomIds,
    required this.imageOrigin,
    required this.onSelectLanguage,
    required this.onClearFilters,
    required this.onOpenLanguagePicker,
    required this.onRetryRooms,
    required this.onLoadMore,
    required this.onRefresh,
    required this.onStartPrompt,
    required this.onRotatePrompt,
    required this.onOpenRoom,
    required this.onOpenProfile,
    required this.onTogglePin,
    required this.onHideRoom,
    this.onCreateRoom,
    this.onCancelJoin,
    this.continueRoom,
    this.searchHistory = const [],
    this.onSearchSubmitted,
    this.newRoomCount = 0,
    this.onShowNewRooms,
    this.notifyEnabled,
    this.onNotifyMe,
    super.key,
  });

  final ScrollController scrollController;
  final List<String> quickLanguages;
  final ValueChanged<UserScrollNotification> onBrowsingScroll;
  final TextEditingController searchController;
  final VoidCallback onSearchChanged;
  final bool hasQuery;
  final Set<String> endedRoomIds;
  final Set<String> unlistedRoomIds;
  final Set<String> unconfirmedRoomIds;
  final Set<String> preferredLanguages;
  final Set<String> followedHosts;
  final String? selectedLanguage;
  final DailyConversationPrompt prompt;
  final List<ListedRoom> recommendedRooms;
  final List<ListedRoom> otherRooms;
  final bool hasRooms;
  final int nowMillis;
  final bool hasHiddenRooms;
  final bool loading;
  final DateTime? staleCacheSince;
  final bool loadingMore;
  final bool liveDirectoryLoading;
  final Object? liveDirectoryError;
  final Object? loadError;
  final Object? loadMoreError;
  final bool canStartRoom;
  final String? currentRoomId;
  final String? confirmedRoomId;
  final String? joiningRoomId;
  final bool availabilityUnknown;
  final Set<String> pinnedRoomIds;
  final Uri imageOrigin;
  final ValueChanged<String?> onSelectLanguage;
  final VoidCallback onClearFilters;
  final VoidCallback onOpenLanguagePicker;
  final VoidCallback onRetryRooms;
  final VoidCallback onLoadMore;
  final Future<void> Function() onRefresh;
  final VoidCallback onStartPrompt;
  final VoidCallback onRotatePrompt;
  final ValueChanged<ListedRoom> onOpenRoom;
  final ValueChanged<String> onOpenProfile;
  final ValueChanged<String> onTogglePin;
  final ValueChanged<String> onHideRoom;
  final VoidCallback? onCreateRoom;
  final VoidCallback? onCancelJoin;
  final ListedRoom? continueRoom;
  final List<String> searchHistory;
  final ValueChanged<String>? onSearchSubmitted;
  final int newRoomCount;
  final VoidCallback? onShowNewRooms;

  /// Existing host-went-live notification preference; null = unavailable.
  final bool? notifyEnabled;
  final VoidCallback? onNotifyMe;

  @override
  Widget build(BuildContext context) {
    return _DiscoveryMotionScope(
      // List identity for insert/filter motion. Featured/continue rooms are
      // excluded: they have their own appear switchers below.
      roomIds: [
        for (final room in recommendedRooms) room.id,
        for (final room in otherRooms) room.id,
      ],
      filterSignature: '$selectedLanguage',
      child: Scaffold(
        // Apple HIG (Rooms only): Create is a toolbar action, not a tab or a
        // floating action button. The same labeled toolbar action is used on
        // Android for this screen so the primary task does not move between
        // platforms; other tabs and the wide navigation rail keep their
        // existing Create affordances.
        body: Semantics(
          label: context.l.rooms,
          namesRoute: true,
          explicitChildNodes: true,
          child: SafeArea(
            top: false,
            child: LayoutBuilder(
              builder: (context, bounds) {
                // HIG inset-grouped margins: 16dp on phones, wider only to
                // center the capped content column on large windows.
                final horizontalPadding =
                    bounds.maxWidth < SadaBreakpoints.medium
                    ? Space.lg
                    : SadaLayout.pageInset(bounds.maxWidth);
                final contentWidth = bounds.maxWidth - 2 * horizontalPadding;
                final isLoading =
                    !hasRooms && (loading || liveDirectoryLoading);
                // Simplify-all: the daily prompt is a quiet-state line only
                // (no rooms, no language filter); rooms are the content.
                final showPrompt =
                    canStartRoom &&
                    !hasQuery &&
                    !hasRooms &&
                    !hasHiddenRooms &&
                    !isLoading &&
                    liveDirectoryError == null &&
                    loadError == null;
                final roomCount = recommendedRooms.length + otherRooms.length;
                // Search is an icon only, and only once the list is long
                // enough to need it; an active query keeps it reachable.
                final searchAvailable = roomCount > 10 || hasQuery;
                final motion = _MotionData.of(context);
                final searchExpanded =
                    hasQuery || (motion?.searchExpanded ?? false);
                final titleScale =
                    MediaQuery.textScalerOf(context).scale(34) / 34;
                final largeText = SadaLayout.stacksForLargeText(
                  context,
                  at: 14,
                );
                final showToolbarCreate =
                    bounds.maxWidth < SadaBreakpoints.navigationRail;
                // Labeled Create only where it cannot squeeze the title;
                // phones get the icon action (tooltip/semantics keep the
                // name) so "Happening now" is never truncated.
                final labelToolbarCreate = bounds.maxWidth >= 560 && !largeText;

                return NotificationListener<UserScrollNotification>(
                  onNotification: (notice) {
                    onBrowsingScroll(notice);
                    return false;
                  },
                  child: Stack(
                    children: [
                      RefreshIndicator.adaptive(
                        onRefresh: onRefresh,
                        child: CustomScrollView(
                          controller: scrollController,
                          restorationId: 'live_discovery_scroll',
                          physics: const AlwaysScrollableScrollPhysics(),
                          slivers: [
                            SliverAppBar.large(
                              key: const ValueKey('rooms-large-title-bar'),
                              pinned: true,
                              automaticallyImplyLeading: false,
                              centerTitle: false,
                              backgroundColor: context.colors.surface,
                              foregroundColor: context.colors.onSurface,
                              surfaceTintColor: Colors.transparent,
                              elevation: 0,
                              scrolledUnderElevation: 0,
                              titleSpacing: horizontalPadding,
                              actionsPadding: EdgeInsetsDirectional.only(
                                end: horizontalPadding,
                              ),
                              collapsedHeight:
                                  Space.xxxxl +
                                  Space.lg +
                                  (titleScale - 1).clamp(0.0, 1.0) * 48,
                              expandedHeight:
                                  128 + (titleScale - 1).clamp(0.0, 1.0) * 64,
                              titleTextStyle: context.text.headlineLarge
                                  ?.copyWith(
                                    color: context.colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                  ),
                              title: Semantics(
                                header: true,
                                child: Text(
                                  context.l.discoveryHappeningNow,
                                  softWrap: true,
                                  maxLines: 2,
                                ),
                              ),
                              actions: [
                                if (searchAvailable)
                                  IconButton(
                                    key: const ValueKey('rooms-search-toggle'),
                                    tooltip: context.l.searchLoadedRooms,
                                    isSelected: searchExpanded,
                                    onPressed: () => motion?.setSearchExpanded(
                                      !searchExpanded,
                                    ),
                                    icon: const Icon(Icons.search),
                                  ),
                                if (showToolbarCreate)
                                  _CreateRoomToolbarAction(
                                    labeled: labelToolbarCreate,
                                    onPressed: onCreateRoom,
                                  ),
                              ],
                            ),
                            if (loading && hasRooms)
                              const SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.symmetric(
                                    vertical: Space.xs,
                                  ),
                                  child: Center(child: SadaLoadingIndicator()),
                                ),
                              ),
                            SliverPadding(
                              padding: EdgeInsetsDirectional.fromSTEB(
                                horizontalPadding,
                                Space.sm,
                                horizontalPadding,
                                Space.md,
                              ),
                              sliver: SliverList.list(
                                children: [
                                  // Expanded search (icon in the toolbar, only
                                  // with >10 rooms) glides open/closed; recent
                                  // searches stagger in under the field.
                                  _AppearSwitcher(
                                    child: searchExpanded
                                        ? Padding(
                                            key: const ValueKey('search-open'),
                                            padding: const EdgeInsets.only(
                                              bottom: Space.sm,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                _DiscoverySearchField(
                                                  controller: searchController,
                                                  hasQuery: hasQuery,
                                                  onChanged: onSearchChanged,
                                                  onSubmitted:
                                                      onSearchSubmitted,
                                                  onCollapse: () =>
                                                      motion?.setSearchExpanded(
                                                        false,
                                                      ),
                                                ),
                                                _AppearSwitcher(
                                                  child:
                                                      !hasQuery &&
                                                          searchHistory
                                                              .isNotEmpty
                                                      ? Padding(
                                                          key: ValueKey(
                                                            'search-history-${searchHistory.join('|')}',
                                                          ),
                                                          padding:
                                                              const EdgeInsets.only(
                                                                top: Space.xs,
                                                              ),
                                                          child: Semantics(
                                                            label: context
                                                                .l
                                                                .recentSearches,
                                                            child: Wrap(
                                                              spacing: Space.xs,
                                                              runSpacing:
                                                                  Space.xs,
                                                              children: [
                                                                for (
                                                                  var i = 0;
                                                                  i <
                                                                      searchHistory
                                                                          .length;
                                                                  i++
                                                                )
                                                                  _ChipEntrance(
                                                                    key: ValueKey(
                                                                      'search-history-${searchHistory[i]}',
                                                                    ),
                                                                    index: i,
                                                                    child: ActionChip(
                                                                      label: Text(
                                                                        searchHistory[i],
                                                                      ),
                                                                      onPressed: () {
                                                                        searchController.text =
                                                                            searchHistory[i];
                                                                        onSearchChanged();
                                                                      },
                                                                    ),
                                                                  ),
                                                              ],
                                                            ),
                                                          ),
                                                        )
                                                      : const SizedBox.shrink(
                                                          key: ValueKey(
                                                            'search-history-empty',
                                                          ),
                                                        ),
                                                ),
                                              ],
                                            ),
                                          )
                                        : const SizedBox.shrink(
                                            key: ValueKey('search-closed'),
                                          ),
                                  ),
                                  _AppearSwitcher(
                                    child: continueRoom == null
                                        ? const SizedBox.shrink(
                                            key: ValueKey('continue-empty'),
                                          )
                                        : Padding(
                                            key: ValueKey(
                                              'continue-${continueRoom!.id}',
                                            ),
                                            padding: const EdgeInsets.only(
                                              bottom: Space.md,
                                            ),
                                            child: _ContinueStrip(
                                              room: continueRoom!,
                                              current:
                                                  continueRoom!.id ==
                                                  currentRoomId,
                                              joining:
                                                  joiningRoomId ==
                                                  continueRoom!.id,
                                              onOpen: joiningRoomId == null
                                                  ? () => onOpenRoom(
                                                      continueRoom!,
                                                    )
                                                  : null,
                                            ),
                                          ),
                                  ),
                                  _AppearSwitcher(
                                    child: showPrompt
                                        ? Padding(
                                            key: const ValueKey('daily-prompt'),
                                            padding: const EdgeInsets.only(
                                              bottom: Space.md,
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                DailyConversationCard(
                                                  prompt: prompt,
                                                  onStartRoom: onStartPrompt,
                                                  onRotatePrompt:
                                                      onRotatePrompt,
                                                ),
                                                Align(
                                                  alignment:
                                                      AlignmentDirectional
                                                          .centerStart,
                                                  child: _notifyButton(context),
                                                ),
                                              ],
                                            ),
                                          )
                                        : const SizedBox.shrink(
                                            key: ValueKey('daily-empty'),
                                          ),
                                  ),
                                  if (staleCacheSince case final savedAt?) ...[
                                    Semantics(
                                      liveRegion: true,
                                      child: Row(
                                        spacing: Space.xs,
                                        children: [
                                          Icon(
                                            Icons.history,
                                            size: 16,
                                            color:
                                                context.colors.onSurfaceVariant,
                                          ),
                                          Expanded(
                                            child: Text(
                                              context.l.discoveryStaleRooms(
                                                TimeOfDay.fromDateTime(savedAt)
                                                    .format(context),
                                              ),
                                              style: context.text.bodySmall
                                                  ?.copyWith(
                                                    color: context
                                                        .colors
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: Space.sm),
                                  ],
                                ],
                              ),
                            ),
                            PinnedHeaderSliver(
                              child: Material(
                                color: context.colors.surface,
                                child: Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                    horizontalPadding,
                                    Space.xs,
                                    horizontalPadding,
                                    Space.xs,
                                  ),
                                  child: DiscoveryLanguageFilters(
                                    languages: quickLanguages,
                                    selectedLanguage: selectedLanguage,
                                    onSelected: onSelectLanguage,
                                    onMore: onOpenLanguagePicker,
                                  ),
                                ),
                              ),
                            ),
                            if (isLoading ||
                                liveDirectoryError != null ||
                                loadError != null)
                              SliverPadding(
                                padding: EdgeInsetsDirectional.fromSTEB(
                                  horizontalPadding,
                                  Space.sm,
                                  horizontalPadding,
                                  Space.sm,
                                ),
                                sliver: SliverList.list(
                                  children: [
                                    if (liveDirectoryError != null ||
                                        loadError != null) ...[
                                      const SizedBox(height: Space.sm),
                                      RequestFeedback(
                                        loadError ?? liveDirectoryError!,
                                        onRetryRooms,
                                      ),
                                    ],
                                    if (isLoading) ...[
                                      const SizedBox(height: Space.sm),
                                      // Skeleton entrance; content cards then
                                      // fade/expand in as entering items, so
                                      // skeleton -> content reads as one
                                      // fade-through across the sliver swap.
                                      _AppearSwitcher(
                                        child: const _RoomsLoadingState(
                                          key: ValueKey('rooms-skeleton'),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            if (!hasRooms &&
                                !showPrompt &&
                                !isLoading &&
                                liveDirectoryError == null &&
                                loadError == null)
                              SliverPadding(
                                padding: EdgeInsetsDirectional.symmetric(
                                  horizontal: horizontalPadding,
                                ),
                                sliver: SliverToBoxAdapter(
                                  // Empty reasons crossfade in place instead of
                                  // swapping copy abruptly on filter changes.
                                  child: SadaMotion.fadeThrough(
                                    context,
                                    child: KeyedSubtree(
                                      key: ValueKey(
                                        'empty-$selectedLanguage-'
                                        '$hasQuery-$hasHiddenRooms',
                                      ),
                                      child: _emptyRoomsCard(
                                        context,
                                        selectedLanguage,
                                        hasHiddenRooms: hasHiddenRooms,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // One silent best-match list: recommended rooms
                            // rank first, no section headings or scope/sort
                            // chrome.
                            ..._roomSlivers(
                              context,
                              rooms: [...recommendedRooms, ...otherRooms],
                              contentWidth: contentWidth,
                              horizontalPadding: horizontalPadding,
                            ),
                            if (!hasQuery &&
                                (loadingMore || loadMoreError != null))
                              SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsetsDirectional.fromSTEB(
                                    horizontalPadding,
                                    Space.sm,
                                    horizontalPadding,
                                    Space.md,
                                  ),
                                  child: loadMoreError == null
                                      ? const Center(
                                          child: SadaLoadingIndicator(
                                            showLabel: true,
                                            expressive: true,
                                          ),
                                        )
                                      : RequestFeedback(
                                          loadMoreError!,
                                          onLoadMore,
                                        ),
                                ),
                              ),
                            // Bottom inset so the last Join clears the
                            // navigation bar, room banner and pill.
                            const SliverToBoxAdapter(
                              child: SizedBox(height: Space.xxxxl * 3),
                            ),
                          ],
                        ),
                      ),
                      PositionedDirectional(
                        start: 0,
                        end: 0,
                        bottom: Space.md,
                        child: Center(
                          child: AnimatedSwitcher(
                            duration: SadaMotion.duration(
                              context,
                              SadaMotion.emphasized,
                            ),
                            reverseDuration: SadaMotion.duration(
                              context,
                              SadaMotion.standard,
                            ),
                            // Mild spring overshoot is reserved for this small
                            // attention element (HIG); exit accelerates away.
                            switchInCurve: SadaMotion.spring,
                            switchOutCurve: SadaMotion.emphasizedAccelerate,
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: ScaleTransition(
                                    scale: Tween<double>(
                                      begin: 0.8,
                                      end: 1,
                                    ).animate(animation),
                                    child: SlideTransition(
                                      position: Tween<Offset>(
                                        begin: const Offset(0, 0.6),
                                        end: Offset.zero,
                                      ).animate(animation),
                                      child: child,
                                    ),
                                  ),
                                ),
                            child: newRoomCount > 0
                                ? Semantics(
                                    // Keyed by visibility only: count changes
                                    // update the label in place, no re-entrance.
                                    key: const ValueKey(
                                      'rooms-new-pill-visible',
                                    ),
                                    liveRegion: true,
                                    child: FilledButton.icon(
                                      key: const ValueKey('rooms-new-pill'),
                                      onPressed: onShowNewRooms,
                                      icon: const Icon(
                                        Icons.arrow_upward,
                                        size: 18,
                                      ),
                                      label: Text(
                                        context.l.newRoomsPill(newRoomCount),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(
                                    key: ValueKey('rooms-new-pill-empty'),
                                  ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _roomSlivers(
    BuildContext context, {
    required List<ListedRoom> rooms,
    required double contentWidth,
    required double horizontalPadding,
  }) {
    if (rooms.isEmpty) return const [];
    final wide = RoomDiscoveryCard.useGrid(context, contentWidth);
    Widget item(int index) {
      if (!wide) {
        return Padding(
          key: ValueKey('room-item-${rooms[index].id}'),
          padding: const EdgeInsets.only(bottom: Space.md),
          child: _RoomItemMotion(
            roomId: rooms[index].id,
            index: index,
            child: _roomCard(context, rooms[index]),
          ),
        );
      }
      final first = index * 2;
      final second = first + 1;
      return Padding(
        key: ValueKey('room-row-${rooms[first].id}'),
        padding: const EdgeInsets.only(bottom: Space.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _RoomItemMotion(
                roomId: rooms[first].id,
                index: first,
                child: _roomCard(context, rooms[first]),
              ),
            ),
            const SizedBox(width: Space.md),
            Expanded(
              child: second < rooms.length
                  ? _RoomItemMotion(
                      roomId: rooms[second].id,
                      index: second,
                      child: _roomCard(context, rooms[second]),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }

    final itemCount = wide ? (rooms.length + 1) ~/ 2 : rooms.length;
    // Keyed children: reorder (ranking/pin/presence) moves the existing
    // card element in the single-column list; the wide grid re-pairs
    // rows, so a card crossing a pair boundary remounts at rest (no
    // entrance replay, since it is not entering). A SliverAnimatedList
    // rewrite was rejected: it needs imperative insert/remove calls
    // reconciled against server snapshots, pagination and the frozen
    // while-scrolling list, and ghost rows for leaving rooms would stay
    // joinable/semantically present after the server ended or hid them.
    // Entering rooms therefore animate implicitly (size + fade + slide)
    // and leaving rooms are removed at once while the remaining keyed
    // cards keep their state.
    //
    // Up to two pages the list delegate is exact-extent: the builder's
    // estimated max extent can undershoot with variable card heights
    // and trap the last Join under the navigation bar. Beyond that the
    // lazy builder keeps memory bounded.
    final sliver = rooms.length <= 40
        ? SliverList.list(
            children: [for (var i = 0; i < itemCount; i++) item(i)],
          )
        : SliverList.builder(
            itemCount: itemCount,
            findChildIndexCallback: (key) {
              if (key is! ValueKey<String>) return null;
              final prefix = wide ? 'room-row-' : 'room-item-';
              if (!key.value.startsWith(prefix)) return null;
              final id = key.value.substring(prefix.length);
              final index = rooms.indexWhere((room) => room.id == id);
              if (index < 0) return null;
              return wide ? index ~/ 2 : index;
            },
            itemBuilder: (context, index) => item(index),
          );
    return [
      SliverPadding(
        padding: EdgeInsetsDirectional.symmetric(horizontal: horizontalPadding),
        sliver: sliver,
      ),
    ];
  }

  Widget _emptyRoomsCard(
    BuildContext context,
    String? language, {
    required bool hasHiddenRooms,
  }) {
    // One primary action (Start a room); Notify is secondary text only.
    // Language/search/hidden recovery is the All chip / search field, so
    // no extra filter buttons compete here.
    final message = hasQuery
        ? context.l.discoveryNoLoadedMatches
        : language != null
        ? context.l.noRoomsInLanguage(languageLabel(context, language))
        : context.l.noRoomsLiveNow;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.xs,
        vertical: Space.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: context.text.bodyMedium?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (onCreateRoom != null)
                FilledButton(
                  key: const ValueKey('discovery-empty-create-room'),
                  onPressed: onCreateRoom,
                  child: Text(context.l.startRoom),
                ),
              _notifyButton(context),
            ],
          ),
        ],
      ),
    );
  }

  Widget _notifyButton(BuildContext context) => _notifyButtonIn(context, this);

  Widget _roomCard(BuildContext context, ListedRoom room) => RoomDiscoveryCard(
    key: ValueKey('live-discovery-room-${room.id}'),
    room: room,
    imageOrigin: imageOrigin,
    currentRoom: room.id == currentRoomId,
    membershipConfirmed: room.id == confirmedRoomId,
    nowMillis: nowMillis,
    recommended: preferredLanguages.contains(room.language),
    followedHost: followedHosts.contains(room.hostId),
    availabilityUnknown:
        availabilityUnknown ||
        unlistedRoomIds.contains(room.id) ||
        unconfirmedRoomIds.contains(room.id),
    ended: endedRoomIds.contains(room.id),
    joinBlocked:
        joiningRoomId != null ||
        unlistedRoomIds.contains(room.id) ||
        (loading &&
            room.id != currentRoomId &&
            unconfirmedRoomIds.contains(room.id)),
    joining: joiningRoomId == room.id,
    pinned: pinnedRoomIds.contains(room.id),
    onAction: () {
      if ((availabilityUnknown || unconfirmedRoomIds.contains(room.id)) &&
          room.id != currentRoomId) {
        onRetryRooms();
      } else {
        onOpenRoom(room);
      }
    },
    onTogglePin: () => onTogglePin(room.id),
    onHide: () => onHideRoom(room.id),
    onOpenProfile: onOpenProfile,
    onCancelJoin: onCancelJoin,
    onCreateRoom: onCreateRoom,
    onBrowseRooms: onClearFilters,
  );
}

Widget _notifyButtonIn(BuildContext context, LiveDiscoveryView view) {
  if (view.onNotifyMe == null || view.notifyEnabled == null) {
    return const SizedBox.shrink();
  }
  final enabled = view.notifyEnabled!;
  return TextButton.icon(
    key: const ValueKey('discovery-empty-notify'),
    onPressed: enabled ? null : view.onNotifyMe,
    icon: Icon(enabled ? Icons.notifications_active : Icons.notifications_none),
    label: Text(
      enabled ? context.l.notificationsOn : context.l.notifyMe,
      semanticsLabel:
          '${enabled ? context.l.notificationsOn : context.l.notifyMe}: '
          '${context.l.notifyFollowedHosts}',
    ),
  );
}

/// Labeled Rooms Create action for the collapsing toolbar. At very
/// narrow widths or enlarged text it becomes an icon action with the same
/// tooltip/semantic label so the large title is never squeezed out.
class _CreateRoomToolbarAction extends StatelessWidget {
  const _CreateRoomToolbarAction({
    required this.labeled,
    required this.onPressed,
  });

  final bool labeled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (!labeled) {
      return IconButton.filledTonal(
        key: const ValueKey('rooms-create-room'),
        tooltip: context.l.createRoom,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: context.colors.primaryContainer,
          foregroundColor: context.colors.onPrimaryContainer,
          minimumSize: const Size(Space.xxxxl, Space.xxxxl),
        ),
        icon: const Icon(Icons.add),
      );
    }
    return FilledButton.tonalIcon(
      key: const ValueKey('rooms-create-room'),
      onPressed: onPressed,
      style: context.tonalActionStyle.copyWith(
        minimumSize: const WidgetStatePropertyAll(
          Size(Space.xxxxl, Space.xxxxl),
        ),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: Space.md),
        ),
      ),
      icon: const Icon(Icons.add),
      label: Text(context.l.createRoom),
    );
  }
}

/// First-load skeleton room cards. Static (reduced-motion safe); the
/// loading label is announced once instead of describing each placeholder.
class _RoomsLoadingState extends StatelessWidget {
  const _RoomsLoadingState({super.key});

  @override
  Widget build(BuildContext context) {
    final block = context.colors.surfaceContainerHighest;
    Widget bar(double fraction, double height) => FractionallySizedBox(
      widthFactor: fraction,
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          color: block,
          borderRadius: BorderRadius.circular(Space.xs),
        ),
      ),
    );
    return Semantics(
      liveRegion: true,
      label: context.l.loadingRooms,
      child: ExcludeSemantics(
        child: Card.filled(
          key: const ValueKey('rooms-loading-skeleton'),
          margin: EdgeInsets.zero,
          color: context.colors.surfaceContainer,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Space.md,
              children: [bar(0.4, 14), bar(0.8, 20), bar(0.6, 14)],
            ),
          ),
        ),
      ),
    );
  }
}

/// One-tap way back: current / last / followed-host room.
class _ContinueStrip extends StatelessWidget {
  const _ContinueStrip({
    required this.room,
    required this.current,
    required this.joining,
    required this.onOpen,
  });

  final ListedRoom room;
  final bool current;
  final bool joining;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Card.filled(
      key: const ValueKey('rooms-continue-strip'),
      margin: EdgeInsets.zero,
      color: colors.primaryContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: joining ? null : onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.md,
            vertical: Space.sm,
          ),
          child: Row(
            children: [
              Icon(Icons.replay, color: colors.onPrimaryContainer),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l.continueRoom,
                      style: context.text.labelMedium?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    Text(
                      room.title,
                      style: context.text.titleSmall?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      [
                        languageLabel(context, room.language),
                        if (room.host != null)
                          context.l.roomHostedBy(room.host!),
                        context.l.roomAttendance(room.count),
                      ].join(' · '),
                      style: context.text.bodySmall?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              AnimatedSwitcher(
                duration: SadaMotion.duration(context, SadaMotion.standard),
                switchInCurve: SadaMotion.emphasizedDecelerate,
                switchOutCurve: SadaMotion.emphasizedAccelerate,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(
                    scale: Tween<double>(
                      begin: 0.96,
                      end: 1,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: joining
                    ? const SizedBox.square(
                        key: ValueKey('continue-joining'),
                        dimension: 18,
                        child: SadaLoadingIndicator(strokeWidth: 2),
                      )
                    : FilledButton(
                        key: const ValueKey('continue-join'),
                        onPressed: onOpen,
                        child: Text(
                          current ? context.l.returnShort : context.l.joinShort,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tracks which room ids are genuinely entering and when the filter/scope/
/// sort signature changed, so list motion never replays for the initial
/// (possibly cached) page or for cards scrolled back into view.
class _DiscoveryMotionScope extends StatefulWidget {
  const _DiscoveryMotionScope({
    required this.roomIds,
    required this.filterSignature,
    required this.child,
  });

  final List<String> roomIds;
  final String filterSignature;
  final Widget child;

  @override
  State<_DiscoveryMotionScope> createState() => _DiscoveryMotionScopeState();
}

class _DiscoveryMotionScopeState extends State<_DiscoveryMotionScope> {
  // Initialized in initState, not lazily: a late initializer would read
  // the already-updated widget on first access in didUpdateWidget.
  late Set<String> _seen;

  @override
  void initState() {
    super.initState();
    _seen = widget.roomIds.toSet();
  }

  Set<String> _entering = {};
  var _epoch = 0;
  var _searchExpanded = false;

  @override
  void didUpdateWidget(_DiscoveryMotionScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = widget.roomIds.toSet();
    if (widget.filterSignature != oldWidget.filterSignature) {
      // Language change: fade-through the incoming set. Rooms
      // that persist crossfade in place; rooms that leave are removed by
      // the data (see _roomSlivers for why they are not ghosted).
      _epoch++;
      _entering = ids;
      _seen = ids;
    } else {
      _entering = ids.difference(_seen);
      _seen.addAll(ids);
    }
  }

  void _claim(String roomId) => _entering.remove(roomId);

  void _setSearchExpanded(bool expanded) {
    if (_searchExpanded != expanded) {
      setState(() => _searchExpanded = expanded);
    }
  }

  @override
  Widget build(BuildContext context) => _MotionData(
    enteringIds: _entering,
    epoch: _epoch,
    claim: _claim,
    searchExpanded: _searchExpanded,
    setSearchExpanded: _setSearchExpanded,
    child: widget.child,
  );
}

class _MotionData extends InheritedWidget {
  const _MotionData({
    required this.enteringIds,
    required this.epoch,
    required this.claim,
    required this.searchExpanded,
    required this.setSearchExpanded,
    required super.child,
  });

  final Set<String> enteringIds;
  final int epoch;
  final ValueChanged<String> claim;
  final bool searchExpanded;
  final ValueChanged<bool> setSearchExpanded;

  static _MotionData? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MotionData>();

  @override
  bool updateShouldNotify(_MotionData oldWidget) =>
      epoch != oldWidget.epoch ||
      searchExpanded != oldWidget.searchExpanded ||
      !identical(enteringIds, oldWidget.enteringIds);
}

/// Implicit insert / filter fade-through for one room card. Entering rooms
/// expand (height) while fading and rising, so neighbours move smoothly
/// instead of jumping; filter changes fade/rise in place at full height.
/// Interruptible: a new epoch restarts from the current frame's data, and
/// Reduce Motion renders the final state immediately.
class _RoomItemMotion extends StatefulWidget {
  const _RoomItemMotion({
    required this.roomId,
    required this.index,
    required this.child,
  });

  final String roomId;
  final int index;
  final Widget child;

  @override
  State<_RoomItemMotion> createState() => _RoomItemMotionState();
}

class _RoomItemMotionState extends State<_RoomItemMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  );
  late Animation<double> _curve = const AlwaysStoppedAnimation(1);
  var _expand = false;
  int? _epoch;
  _MotionData? _data;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final data = _MotionData.of(context);
    _data = data;
    if (data == null) return;
    if (_epoch == null) {
      _epoch = data.epoch;
      if (data.enteringIds.contains(widget.roomId)) {
        _expand = true;
        _start();
      }
    } else if (data.epoch != _epoch) {
      _epoch = data.epoch;
      _expand = false;
      if (data.enteringIds.contains(widget.roomId)) _start();
    }
  }

  void _start() {
    if (SadaMotion.shouldReduceMotion(context)) {
      _controller.value = 1;
      _data?.claim(widget.roomId);
      return;
    }
    // Short capped stagger for the first visible cards only; lazy-built
    // cards further down never wait on a long cascade.
    final delay = Duration(milliseconds: (widget.index.clamp(0, 5)) * 30);
    final total = SadaMotion.emphasized + delay;
    _controller.duration = total;
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(
        delay.inMilliseconds / total.inMilliseconds,
        1,
        curve: SadaMotion.emphasizedDecelerate,
      ),
      reverseCurve: SadaMotion.emphasizedAccelerate,
    );
    _controller.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted) _data?.claim(widget.roomId);
    });
  }

  @override
  void dispose() {
    // No claim here: layout churn can remount a just-inserted card, and
    // it must still enter. The scope clears entering on its next update,
    // so a later scroll-back does not replay.
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) {
      final value = _curve.value.clamp(0.0, 1.0);
      return ClipRect(
        child: Align(
          alignment: AlignmentDirectional.topStart,
          heightFactor: _expand ? value.clamp(0.001, 1.0) : 1,
          child: Opacity(
            opacity: value,
            child: Transform.translate(
              offset: Offset(0, 12 * (1 - value)),
              child: child,
            ),
          ),
        ),
      );
    },
  );
}

/// Entrance/exit for a slot that stays in the layout (continue strip,
/// featured/daily swap, history chips, filter status, skeleton): the
/// outgoing child shrinks/fades while the incoming grows/fades, so the
/// surrounding list glides instead of jumping. Reduce Motion cuts.
class _AppearSwitcher extends StatelessWidget {
  const _AppearSwitcher({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: SadaMotion.duration(context, SadaMotion.emphasized),
    reverseDuration: SadaMotion.duration(context, SadaMotion.standard),
    switchInCurve: SadaMotion.emphasizedDecelerate,
    switchOutCurve: SadaMotion.emphasizedAccelerate,
    layoutBuilder: (current, previous) => Stack(
      alignment: AlignmentDirectional.topStart,
      children: [...previous, ?current],
    ),
    transitionBuilder: (child, animation) => SizeTransition(
      sizeFactor: animation,
      alignment: AlignmentDirectional.topStart,
      child: FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.08),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      ),
    ),
    // Full width so cards keep stretching inside the switcher's stack.
    child: SizedBox(width: double.infinity, child: child),
  );
}

/// Staggered fade/rise for one recent-search chip.
class _ChipEntrance extends StatefulWidget {
  const _ChipEntrance({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  @override
  State<_ChipEntrance> createState() => _ChipEntranceState();
}

class _ChipEntranceState extends State<_ChipEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  );
  late Animation<double> _curve = const AlwaysStoppedAnimation(1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.value != 1 || _curve is! AlwaysStoppedAnimation) return;
    if (SadaMotion.shouldReduceMotion(context)) return;
    final delay = Duration(milliseconds: widget.index.clamp(0, 5) * 40);
    final total = SadaMotion.standard + delay;
    _controller.duration = total;
    _curve = CurvedAnimation(
      parent: _controller,
      curve: Interval(
        delay.inMilliseconds / total.inMilliseconds,
        1,
        curve: SadaMotion.emphasizedDecelerate,
      ),
    );
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.35),
        end: Offset.zero,
      ).animate(_curve),
      child: widget.child,
    ),
  );
}

/// Loaded-rooms search field. Focus lifts the field (elevation, primary
/// outline and icon, slight scale) with emphasized deceleration; the clear
/// action scales/fades in. Reduce Motion applies the focused state at once
/// without the scale.
class _DiscoverySearchField extends StatefulWidget {
  const _DiscoverySearchField({
    required this.controller,
    required this.hasQuery,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCollapse,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final VoidCallback onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback onCollapse;

  @override
  State<_DiscoverySearchField> createState() => _DiscoverySearchFieldState();
}

class _DiscoverySearchFieldState extends State<_DiscoverySearchField> {
  final _focusNode = FocusNode();
  var _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted && _focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    final colors = context.colors;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _focused ? 1 : 0),
      duration: SadaMotion.duration(context, SadaMotion.standard),
      curve: _focused
          ? SadaMotion.emphasizedDecelerate
          : SadaMotion.emphasizedAccelerate,
      builder: (context, value, _) => Transform.scale(
        scale: reduceMotion ? 1 : 1 + 0.012 * value,
        child: InputDecorationTheme(
          filled: false,
          constraints: const BoxConstraints(),
          child: SearchBar(
            key: const ValueKey('rooms-loaded-search'),
            controller: widget.controller,
            focusNode: _focusNode,
            autoFocus: true,
            textInputAction: TextInputAction.search,
            hintText: context.l.searchLoadedRooms,
            elevation: WidgetStatePropertyAll(2 * value),
            side: WidgetStatePropertyAll(
              BorderSide(
                color: colors.primary.withValues(alpha: value),
                width: 1.5 * value,
              ),
            ),
            leading: Icon(
              Icons.search,
              color: Color.lerp(colors.onSurfaceVariant, colors.primary, value),
            ),
            trailing: [
              AnimatedSwitcher(
                duration: SadaMotion.duration(context, SadaMotion.standard),
                switchInCurve: SadaMotion.spring,
                switchOutCurve: SadaMotion.emphasizedAccelerate,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: ScaleTransition(scale: animation, child: child),
                ),
                child: widget.hasQuery
                    ? IconButton(
                        key: const ValueKey('rooms-search-clear'),
                        tooltip: context.l.clearSearch,
                        onPressed: () {
                          widget.controller.clear();
                          widget.onChanged();
                        },
                        icon: const Icon(Icons.clear),
                      )
                    : IconButton(
                        key: const ValueKey('rooms-search-close'),
                        tooltip: context.l.close,
                        onPressed: widget.onCollapse,
                        icon: const Icon(Icons.close),
                      ),
              ),
            ],
            onChanged: (_) => widget.onChanged(),
            onSubmitted: (value) => widget.onSubmitted?.call(value),
          ),
        ),
      ),
    );
  }
}
