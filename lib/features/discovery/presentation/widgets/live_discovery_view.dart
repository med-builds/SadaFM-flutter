import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/discovery/models/daily_conversation_prompt.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/rooms/data/room_topic_options.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/daily_conversation_card.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/discovery_language_filters.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/room_discovery_card.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/last_room_summary_card.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

class LiveDiscoveryView extends StatelessWidget {
  const LiveDiscoveryView({
    required this.scrollController,
    required this.quickLanguages,
    required this.onBrowsingScroll,
    required this.forYouOnly,
    required this.onDiscoveryModeChanged,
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
    required this.featuredRoom,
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
    this.sort = 'best',
    this.onSortChanged,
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
  final bool forYouOnly;
  final ValueChanged<bool> onDiscoveryModeChanged;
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
  final ListedRoom? featuredRoom;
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
  final String sort;
  final ValueChanged<String>? onSortChanged;
  final List<String> searchHistory;
  final ValueChanged<String>? onSearchSubmitted;
  final int newRoomCount;
  final VoidCallback? onShowNewRooms;

  /// Existing host-went-live notification preference; null = unavailable.
  final bool? notifyEnabled;
  final VoidCallback? onNotifyMe;

  @override
  Widget build(BuildContext context) => Scaffold(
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
            final horizontalPadding = bounds.maxWidth < SadaBreakpoints.medium
                ? Space.lg
                : SadaLayout.pageInset(bounds.maxWidth);
            final contentWidth = bounds.maxWidth - 2 * horizontalPadding;
            final isLoading = !hasRooms && (loading || liveDirectoryLoading);
            final showPrompt =
                canStartRoom &&
                !hasQuery &&
                !hasRooms &&
                !hasHiddenRooms &&
                !isLoading &&
                liveDirectoryError == null &&
                loadError == null;
            final liveCount = availabilityUnknown || isLoading
                ? 0
                : recommendedRooms
                      .followedBy(otherRooms)
                      .followedBy([?featuredRoom])
                      .where(
                        (room) =>
                            !unlistedRoomIds.contains(room.id) &&
                            !unconfirmedRoomIds.contains(room.id) &&
                            !endedRoomIds.contains(room.id),
                      )
                      .length;
            final titleScale = MediaQuery.textScalerOf(context).scale(34) / 34;
            final largeText = SadaLayout.stacksForLargeText(context, at: 14);
            final showToolbarCreate =
                bounds.maxWidth < SadaBreakpoints.navigationRail;
            final labelToolbarCreate = bounds.maxWidth >= 360 && !largeText;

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
                          collapsedHeight: Space.xxxxl + Space.lg,
                          expandedHeight:
                              128 + (titleScale - 1).clamp(0.0, 1.0) * 64,
                          titleTextStyle: context.text.headlineLarge?.copyWith(
                            color: context.colors.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                          title: Semantics(
                            header: true,
                            child: Text(context.l.discoveryHappeningNow),
                          ),
                          actions: [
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
                              padding: EdgeInsets.symmetric(vertical: Space.xs),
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
                              // HIG search pattern: a real search field directly
                              // under the large title, with All rooms / For you
                              // as its scope control. It still filters loaded
                              // rooms only, as the hint states.
                              InputDecorationTheme(
                                filled: false,
                                constraints: const BoxConstraints(),
                                child: SearchBar(
                                  key: const ValueKey('rooms-loaded-search'),
                                  controller: searchController,
                                  textInputAction: TextInputAction.search,
                                  hintText: context.l.searchLoadedRooms,
                                  leading: const Icon(Icons.search),
                                  trailing: hasQuery
                                      ? [
                                          IconButton(
                                            tooltip: context.l.clearSearch,
                                            onPressed: () {
                                              searchController.clear();
                                              onSearchChanged();
                                            },
                                            icon: const Icon(Icons.clear),
                                          ),
                                        ]
                                      : null,
                                  onChanged: (_) => onSearchChanged(),
                                  onSubmitted: (value) =>
                                      onSearchSubmitted?.call(value),
                                ),
                              ),
                              if (!hasQuery && searchHistory.isNotEmpty) ...[
                                const SizedBox(height: Space.xs),
                                Semantics(
                                  label: context.l.recentSearches,
                                  child: Wrap(
                                    spacing: Space.xs,
                                    runSpacing: Space.xs,
                                    children: [
                                      for (final entry in searchHistory)
                                        ActionChip(
                                          label: Text(entry),
                                          onPressed: () {
                                            searchController.text = entry;
                                            onSearchChanged();
                                          },
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              if (onSortChanged != null) ...[
                                const SizedBox(height: Space.xs),
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: PopupMenuButton<String>(
                                    key: const ValueKey('rooms-sort'),
                                    tooltip: context.l.sortRooms,
                                    initialValue: sort,
                                    onSelected: onSortChanged,
                                    itemBuilder: (context) => [
                                      PopupMenuItem(
                                        value: 'best',
                                        child: Text(context.l.bestMatch),
                                      ),
                                      PopupMenuItem(
                                        value: 'active',
                                        child: Text(context.l.mostActive),
                                      ),
                                    ],
                                    child: Chip(
                                      avatar: const Icon(Icons.sort, size: 18),
                                      label: Text(
                                        sort == 'active'
                                            ? context.l.mostActive
                                            : context.l.bestMatch,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                              if (preferredLanguages.isNotEmpty) ...[
                                const SizedBox(height: Space.sm),
                                LayoutBuilder(
                                  builder: (context, bounds) {
                                    final vertical =
                                        bounds.maxWidth < 240 ||
                                        SadaLayout.stacksForLargeText(
                                          context,
                                          at: 14,
                                        );
                                    return SegmentedButton<bool>(
                                      key: ValueKey(vertical),
                                      showSelectedIcon: true,
                                      segments: [
                                        ButtonSegment(
                                          value: false,
                                          label: Text(
                                            context.l.discoveryAllRooms,
                                          ),
                                        ),
                                        ButtonSegment(
                                          value: true,
                                          label: Text(context.l.forYou),
                                        ),
                                      ],
                                      selected: {forYouOnly},
                                      direction: vertical
                                          ? Axis.vertical
                                          : Axis.horizontal,
                                      expandedInsets: vertical
                                          ? null
                                          : EdgeInsets.zero,
                                      onSelectionChanged: (selection) =>
                                          onDiscoveryModeChanged(
                                            selection.single,
                                          ),
                                    );
                                  },
                                ),
                              ],
                              if (liveCount > 0) ...[
                                const SizedBox(height: Space.sm),
                                Semantics(
                                  label: context.l.discoveryLiveCount(
                                    liveCount,
                                  ),
                                  excludeSemantics: true,
                                  child: Text(
                                    context.l.discoveryLiveCount(liveCount),
                                    style: context.text.bodyMedium?.copyWith(
                                      color: context.colors.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: Space.md),
                              if (continueRoom case final room?) ...[
                                _ContinueStrip(
                                  room: room,
                                  current: room.id == currentRoomId,
                                  joining: joiningRoomId == room.id,
                                  onOpen: joiningRoomId == null
                                      ? () => onOpenRoom(room)
                                      : null,
                                ),
                                const SizedBox(height: Space.md),
                              ],
                              if (featuredRoom case final room?) ...[
                                _FeaturedRoomBanner(
                                  room: room,
                                  followedHost: followedHosts.contains(
                                    room.hostId,
                                  ),
                                  joining: joiningRoomId == room.id,
                                  onJoin: joiningRoomId == null
                                      ? () => onOpenRoom(room)
                                      : null,
                                  onCancelJoin: onCancelJoin,
                                ),
                                const SizedBox(height: Space.lg),
                              ] else if (showPrompt) ...[
                                DailyConversationCard(
                                  prompt: prompt,
                                  onStartRoom: onStartPrompt,
                                  onRotatePrompt: onRotatePrompt,
                                ),
                                const SizedBox(height: Space.md),
                              ],
                              if (staleCacheSince case final savedAt?) ...[
                                Semantics(
                                  liveRegion: true,
                                  child: Row(
                                    spacing: Space.xs,
                                    children: [
                                      Icon(
                                        Icons.history,
                                        size: 16,
                                        color: context.colors.onSurfaceVariant,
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
                              if (!hasQuery) const LastRoomSummaryCard(),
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
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  DiscoveryLanguageFilters(
                                    languages: quickLanguages,
                                    selectedLanguage: selectedLanguage,
                                    onSelected: onSelectLanguage,
                                    onMore: onOpenLanguagePicker,
                                  ),
                                  if (selectedLanguage != null ||
                                      forYouOnly ||
                                      hasQuery ||
                                      hasHiddenRooms)
                                    Wrap(
                                      alignment: WrapAlignment.spaceBetween,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          selectedLanguage != null
                                              ? context.l
                                                    .discoveryShowingLanguage(
                                                      languageLabel(
                                                        context,
                                                        selectedLanguage!,
                                                      ),
                                                    )
                                              : forYouOnly
                                              ? context.l.forYou
                                              : context.l.clearFilters,
                                          style: context.text.bodySmall
                                              ?.copyWith(
                                                color: context
                                                    .colors
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                        TextButton.icon(
                                          key: const ValueKey(
                                            'discovery-clear-filters',
                                          ),
                                          onPressed: onClearFilters,
                                          icon: const Icon(
                                            Icons.filter_alt_off,
                                          ),
                                          label: Text(context.l.clearFilters),
                                        ),
                                      ],
                                    ),
                                ],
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
                                  const _RoomsLoadingState(),
                                ],
                              ],
                            ),
                          ),
                        if (!hasRooms &&
                            !isLoading &&
                            liveDirectoryError == null &&
                            loadError == null)
                          SliverPadding(
                            padding: EdgeInsetsDirectional.symmetric(
                              horizontal: horizontalPadding,
                            ),
                            sliver: SliverToBoxAdapter(
                              child: _emptyRoomsCard(
                                context,
                                selectedLanguage,
                                hasHiddenRooms: hasHiddenRooms,
                              ),
                            ),
                          ),
                        ..._roomSlivers(
                          context,
                          rooms: recommendedRooms,
                          heading: forYouOnly ? null : context.l.forYou,
                          contentWidth: contentWidth,
                          horizontalPadding: horizontalPadding,
                        ),
                        ..._roomSlivers(
                          context,
                          rooms: otherRooms,
                          heading: recommendedRooms.isEmpty
                              ? null
                              : context.l.moreHappeningNow,
                          contentWidth: contentWidth,
                          horizontalPadding: horizontalPadding,
                        ),
                        if (!hasQuery && (loadingMore || loadMoreError != null))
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
                                  : RequestFeedback(loadMoreError!, onLoadMore),
                            ),
                          ),
                        SliverToBoxAdapter(child: SizedBox(height: Space.lg)),
                      ],
                    ),
                  ),
                  if (newRoomCount > 0)
                    PositionedDirectional(
                      start: 0,
                      end: 0,
                      bottom: Space.md,
                      child: Center(
                        child: FilledButton.icon(
                          key: const ValueKey('rooms-new-pill'),
                          onPressed: onShowNewRooms,
                          icon: const Icon(Icons.arrow_upward, size: 18),
                          label: Text(context.l.newRoomsPill(newRoomCount)),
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
  );

  List<Widget> _roomSlivers(
    BuildContext context, {
    required List<ListedRoom> rooms,
    required String? heading,
    required double contentWidth,
    required double horizontalPadding,
  }) {
    if (rooms.isEmpty) return const [];
    final wide = RoomDiscoveryCard.useGrid(context, contentWidth);
    return [
      if (heading != null)
        SliverPadding(
          padding: EdgeInsetsDirectional.fromSTEB(
            horizontalPadding,
            Space.sm,
            horizontalPadding,
            Space.xs,
          ),
          sliver: SliverToBoxAdapter(
            child: Semantics(
              header: true,
              child: Text(heading, style: context.text.titleMedium),
            ),
          ),
        ),
      SliverPadding(
        padding: EdgeInsetsDirectional.symmetric(horizontal: horizontalPadding),
        sliver: wide
            ? SliverList.builder(
                itemCount: (rooms.length + 1) ~/ 2,
                itemBuilder: (context, index) {
                  final first = index * 2;
                  final second = first + 1;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: Space.md),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: _roomCard(context, rooms[first])),
                        const SizedBox(width: Space.md),
                        Expanded(
                          child: second < rooms.length
                              ? _roomCard(context, rooms[second])
                              : const SizedBox.shrink(),
                        ),
                      ],
                    ),
                  );
                },
              )
            : SliverList.builder(
                itemCount: rooms.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: Space.md),
                  child: _roomCard(context, rooms[index]),
                ),
              ),
      ),
    ];
  }

  Widget _emptyRoomsCard(
    BuildContext context,
    String? language, {
    required bool hasHiddenRooms,
  }) {
    // Web quiet state: plain status line + text action, no card.
    if (language == null && !hasQuery && !forYouOnly && !hasHiddenRooms) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.xs,
          vertical: Space.sm,
        ),
        child: Wrap(
          spacing: Space.md,
          runSpacing: Space.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                context.l.noRoomsLiveNow,
                style: context.text.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
            if (onCreateRoom != null)
              TextButton(
                key: const ValueKey('discovery-empty-create-room'),
                onPressed: onCreateRoom,
                child: Text(context.l.startRoom),
              ),
            _notifyButton(context),
          ],
        ),
      );
    }
    return Card.filled(
      margin: EdgeInsets.zero,
      color: context.colors.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: Column(
          children: [
            Material(
              color: context.colors.primaryContainer,
              shape: SadaShapes.large,
              child: SizedBox.square(
                dimension: 52,
                child: Icon(
                  language == null ? Icons.mic_none : Icons.translate,
                  color: context.colors.onPrimaryContainer,
                  size: 24,
                ),
              ),
            ),
            const SizedBox(height: Space.md),
            Text(
              hasQuery
                  ? context.l.discoveryNoLoadedMatches
                  : language != null
                  ? context.l.noRoomsInLanguage(
                      languageLabel(context, language),
                    )
                  : forYouOnly
                  ? context.l.discoveryNoPreferredRooms
                  : hasHiddenRooms
                  ? context.l.noRooms
                  : context.l.quietRoomsTitle,
              textAlign: TextAlign.center,
              style: context.text.titleLarge,
            ),
            const SizedBox(height: Space.xs),
            if (!hasHiddenRooms && !hasQuery && !forYouOnly)
              Text(
                language == null
                    ? context.l.quietRoomsMessage
                    : context.l.tryAllLanguages,
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: Space.md),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Space.sm,
              runSpacing: Space.xs,
              children: [
                if (onCreateRoom != null)
                  FilledButton.icon(
                    key: const ValueKey('discovery-empty-create-room'),
                    onPressed: onCreateRoom,
                    icon: const Icon(Icons.add),
                    label: Text(context.l.createRoom),
                  ),
                _notifyButton(context),
                if (hasQuery)
                  FilledButton.tonal(
                    style: context.tonalActionStyle,
                    onPressed: () {
                      searchController.clear();
                      onSearchChanged();
                    },
                    child: Text(context.l.clearSearch),
                  )
                else if (language != null)
                  FilledButton.tonal(
                    style: context.tonalActionStyle,
                    onPressed: () => onSelectLanguage(null),
                    child: Text(context.l.allLanguages),
                  )
                else if (forYouOnly)
                  FilledButton.tonal(
                    style: context.tonalActionStyle,
                    onPressed: () => onDiscoveryModeChanged(false),
                    child: Text(context.l.discoveryAllRooms),
                  )
                else if (hasHiddenRooms)
                  FilledButton.tonal(
                    style: context.tonalActionStyle,
                    onPressed: onClearFilters,
                    child: Text(context.l.clearFilters),
                  ),
              ],
            ),
          ],
        ),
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
  return FilledButton.tonalIcon(
    key: const ValueKey('discovery-empty-notify'),
    style: context.tonalActionStyle,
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

class _FeaturedRoomBanner extends StatelessWidget {
  const _FeaturedRoomBanner({
    required this.room,
    required this.followedHost,
    required this.joining,
    required this.onJoin,
    this.onCancelJoin,
  });

  final ListedRoom room;
  final bool followedHost;
  final bool joining;
  final VoidCallback? onJoin;
  final VoidCallback? onCancelJoin;

  @override
  Widget build(BuildContext context) {
    // The screen only supplies a featured room from a fresh live snapshot.
    final accent = joining ? SadaAccent.ocean : SadaAccent.featuredRoom;
    final tone = accent.colors(context.colors);
    final foreground = tone.onContainer;
    return Card.filled(
      key: const ValueKey('discovery-featured-room'),
      margin: EdgeInsets.zero,
      color: tone.container,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        customBorder: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(20)),
        ),
        splashColor: context.colors.primary.withValues(alpha: 0.08),
        highlightColor: context.colors.primary.withValues(alpha: 0.04),
        focusColor: context.colors.primary.withValues(alpha: 0.08),
        hoverColor: context.colors.primary.withValues(alpha: 0.04),
        onTap: joining ? null : onJoin,
        child: AnimatedContainer(
          duration: SadaMotion.duration(context, SadaMotion.standard),
          curve: SadaMotion.effectsCurve,
          decoration: BoxDecoration(color: tone.container),
          padding: const EdgeInsets.symmetric(
            horizontal: Space.lg,
            vertical: Space.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SadaAccentIcon(
                    icon: joining ? Icons.sync : Icons.sensors,
                    accent: joining
                        ? SadaAccent.ocean
                        : SadaAccent.featuredRoom,
                    extent: Space.xxl,
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: Text(
                      followedHost
                          ? context.l.roomRecommendationFollowedHost
                          : context.l.forYouLanguage(
                              languageLabel(context, room.language),
                            ),
                      style: context.text.labelMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.xs),
              Text(
                room.title,
                style: context.text.titleMedium?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.xs),
              Text(
                [
                  if (room.host != null) context.l.roomHostedBy(room.host!),
                  context.l.roomAttendance(room.count),
                  languageLabel(context, room.language),
                  if (room.nativeLanguage != null)
                    languageLabel(context, room.nativeLanguage!),
                  if (room.topic.trim().isNotEmpty)
                    roomTopicLabel(context.l, room.topic.trim()),
                  if (room.engagement?.activity case final activity?)
                    switch (activity) {
                      'HOT_SEAT' => context.l.hotSeat,
                      'QUIZ_ROUND' => context.l.quiz,
                      'WORD_CHALLENGE' => context.l.wordClue,
                      'TWO_TRUTHS' => context.l.twoTruths,
                      'FINISH_SENTENCE' => context.l.storyChain,
                      'POLL' => context.l.poll,
                      _ => activity,
                    },
                ].join(' · '),
                style: context.text.bodyMedium?.copyWith(color: foreground),
              ),
              const SizedBox(height: Space.sm),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: joining
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox.square(
                            dimension: 18,
                            child: SadaLoadingIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: Space.sm),
                          Flexible(
                            child: Text(
                              context.l.joining,
                              semanticsLabel: context.l.roomJoiningStatus(
                                room.title,
                              ),
                            ),
                          ),
                          if (onCancelJoin != null)
                            TextButton(
                              key: const ValueKey('featured-join-cancel'),
                              onPressed: onCancelJoin,
                              child: Text(context.l.cancel),
                            ),
                        ],
                      )
                    : FilledButton(
                        onPressed: onJoin,
                        child: Text(
                          context.l.join,
                          semanticsLabel: context.l.roomJoinNamed(room.title),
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

/// First-load skeleton room cards. Static (reduced-motion safe); the
/// loading label is announced once instead of describing each placeholder.
class _RoomsLoadingState extends StatelessWidget {
  const _RoomsLoadingState();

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
              if (joining)
                const SizedBox.square(
                  dimension: 18,
                  child: SadaLoadingIndicator(strokeWidth: 2),
                )
              else
                FilledButton(
                  onPressed: onOpen,
                  child: Text(
                    current ? context.l.returnShort : context.l.joinShort,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
