import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/discovery/models/daily_conversation_prompt.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/daily_conversation_card.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/live_discovery_view.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

ListedRoom _room(String id, {String language = 'en'}) =>
    ListedRoom(id, 'Room $id', '', language, 'Host', 3);

/// Direct LiveDiscoveryView harness: motion is a view concern, so these
/// tests drive its inputs instead of the whole directory pipeline.
typedef _Params = ({
  List<ListedRoom> rooms,
  String? selectedLanguage,
  bool loading,
  int newRoomCount,
  ListedRoom? continueRoom,
  String? joiningRoomId,
  List<String> searchHistory,
  bool reduceMotion,
  bool canStartRoom,
  bool? notifyEnabled,
  ValueChanged<String?>? onSelectLanguage,
});

class _Harness {
  _Harness(this.tester);

  final WidgetTester tester;
  final scrollController = ScrollController();
  final searchController = TextEditingController();
  final _transport = MockClient((_) async => http.Response('{}', 200));
  late final _voice = LiveVoice(
    RoomApi(
      ApiClient(
        origin: Uri.https('rooms.test'),
        client: _transport,
        accessToken: () async => 'token',
      ),
    ),
  );
  // One stable app tree: recreating ProviderScope would remount the view
  // and reset its motion state, unlike the real screen's rebuilds.
  final _params = ValueNotifier<_Params>((
    rooms: const [],
    selectedLanguage: null,
    loading: false,
    newRoomCount: 0,
    continueRoom: null,
    joiningRoomId: null,
    searchHistory: const [],
    reduceMotion: false,
    canStartRoom: false,
    notifyEnabled: null,
    onSelectLanguage: null,
  ));
  var _built = false;

  void dispose() {
    scrollController.dispose();
    searchController.dispose();
    _params.dispose();
    _voice.dispose();
    _transport.close();
  }

  Future<void> pump({
    List<ListedRoom> rooms = const [],
    String? selectedLanguage,
    bool loading = false,
    int newRoomCount = 0,
    ListedRoom? continueRoom,
    String? joiningRoomId,
    List<String> searchHistory = const [],
    bool reduceMotion = false,
    bool canStartRoom = false,
    bool? notifyEnabled,
    ValueChanged<String?>? onSelectLanguage,
  }) async {
    _params.value = (
      rooms: rooms,
      selectedLanguage: selectedLanguage,
      loading: loading,
      newRoomCount: newRoomCount,
      continueRoom: continueRoom,
      joiningRoomId: joiningRoomId,
      searchHistory: searchHistory,
      reduceMotion: reduceMotion,
      canStartRoom: canStartRoom,
      notifyEnabled: notifyEnabled,
      onSelectLanguage: onSelectLanguage,
    );
    if (_built) {
      await tester.pump();
      return;
    }
    _built = true;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [liveVoiceProvider.overrideWithValue(_voice)],
        child: MaterialApp(
          locale: const Locale('en'),
          theme: SadaTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ValueListenableBuilder<_Params>(
            valueListenable: _params,
            builder: (context, params, _) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(disableAnimations: params.reduceMotion),
              child: LiveDiscoveryView(
                scrollController: scrollController,
                quickLanguages: const ['en', 'fr'],
                onBrowsingScroll: (_) {},
                searchController: searchController,
                onSearchChanged: () {},
                hasQuery: false,
                endedRoomIds: const {},
                unlistedRoomIds: const {},
                preferredLanguages: const {},
                followedHosts: const {},
                selectedLanguage: params.selectedLanguage,
                prompt: const DailyConversationPrompt(
                  practiceLanguage: 'en',
                  topicLanguage: 'en',
                  topic: 'Talk about travel',
                  category: 'travel',
                ),
                recommendedRooms: const [],
                otherRooms: params.rooms,
                hasRooms: params.rooms.isNotEmpty,
                nowMillis: 0,
                hasHiddenRooms: false,
                loading: params.loading,
                loadingMore: false,
                liveDirectoryLoading: false,
                liveDirectoryError: null,
                loadError: null,
                loadMoreError: null,
                canStartRoom: params.canStartRoom,
                currentRoomId: null,
                confirmedRoomId: null,
                joiningRoomId: params.joiningRoomId,
                availabilityUnknown: false,
                pinnedRoomIds: const {},
                imageOrigin: Uri.https('rooms.test'),
                onSelectLanguage: params.onSelectLanguage ?? (_) {},
                onClearFilters: () {},
                onOpenLanguagePicker: () {},
                onRetryRooms: () {},
                onLoadMore: () {},
                onRefresh: () async {},
                onStartPrompt: () {},
                onRotatePrompt: () {},
                onOpenRoom: (_) {},
                onOpenProfile: (_) {},
                onTogglePin: (_) {},
                onHideRoom: (_) {},
                onCreateRoom: () {},
                continueRoom: params.continueRoom,
                notifyEnabled: params.notifyEnabled,
                onNotifyMe: params.notifyEnabled == null ? null : () {},
                searchHistory: params.searchHistory,
                newRoomCount: params.newRoomCount,
                onShowNewRooms: () {},
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _cardOpacity(WidgetTester tester, String roomId) {
  final opacity = find.ancestor(
    of: find.byKey(ValueKey('live-discovery-room-$roomId')),
    matching: find.byType(Opacity),
  );
  return tester.widget<Opacity>(opacity.first).opacity;
}

void main() {
  testWidgets('new-rooms pill springs in and accelerates out', (tester) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(rooms: [_room('a')]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rooms-new-pill')), findsNothing);

    await harness.pump(rooms: [_room('a')], newRoomCount: 2);
    await tester.pump(const Duration(milliseconds: 60));
    final pill = find.byKey(const ValueKey('rooms-new-pill'));
    expect(pill, findsOneWidget);
    final switcher = tester.widget<AnimatedSwitcher>(
      find.ancestor(of: pill, matching: find.byType(AnimatedSwitcher)).first,
    );
    expect(switcher.switchInCurve, SadaMotion.spring);
    expect(switcher.switchOutCurve, SadaMotion.emphasizedAccelerate);
    expect(switcher.duration, SadaMotion.emphasized);
    final scale = tester.widget<ScaleTransition>(
      find.ancestor(of: pill, matching: find.byType(ScaleTransition)).first,
    );
    expect(scale.scale.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(scale.scale.value, 1);

    // Count changes update in place; clearing animates the exit.
    await harness.pump(rooms: [_room('a')], newRoomCount: 3);
    await tester.pump();
    expect(find.byKey(const ValueKey('rooms-new-pill')), findsOneWidget);
    await harness.pump(rooms: [_room('a')]);
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byKey(const ValueKey('rooms-new-pill')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rooms-new-pill')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inserted room expands in; existing and reordered stay put', (
    tester,
  ) async {
    // Phone width: single-column list (wide grid re-pairs rows instead).
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(rooms: [_room('a')]);
    // Initial page never animates.
    expect(_cardOpacity(tester, 'a'), 1);
    await tester.pumpAndSettle();
    final elementA = tester.element(
      find.byKey(const ValueKey('live-discovery-room-a')),
    );

    await harness.pump(rooms: [_room('new'), _room('a')]);
    await tester.pump(const Duration(milliseconds: 80));
    expect(_cardOpacity(tester, 'new'), lessThan(1));
    expect(_cardOpacity(tester, 'a'), 1);
    await tester.pumpAndSettle();
    expect(_cardOpacity(tester, 'new'), 1);
    expect(
      tester.element(find.byKey(const ValueKey('live-discovery-room-a'))),
      same(elementA),
    );

    // Reorder without a filter change keeps the element and does not
    // replay the entrance.
    await harness.pump(rooms: [_room('a'), _room('new')]);
    await tester.pump(const Duration(milliseconds: 80));
    expect(_cardOpacity(tester, 'a'), 1);
    expect(_cardOpacity(tester, 'new'), 1);
    await tester.pumpAndSettle();
    expect(
      tester.element(find.byKey(const ValueKey('live-discovery-room-a'))),
      same(elementA),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('language filter change fade-throughs the incoming rooms', (
    tester,
  ) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    String? selected;
    await harness.pump(
      rooms: [
        _room('a'),
        _room('b', language: 'fr'),
      ],
      onSelectLanguage: (value) => selected = value,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('discovery-language-fr')));
    await tester.pump();
    expect(selected, 'fr');

    await harness.pump(
      rooms: [_room('b', language: 'fr')],
      selectedLanguage: 'fr',
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(_cardOpacity(tester, 'b'), lessThan(1));
    await tester.pumpAndSettle();
    expect(_cardOpacity(tester, 'b'), 1);
    expect(find.byKey(const ValueKey('live-discovery-room-a')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('skeleton gives way to entering content; empty crossfades', (
    tester,
  ) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(loading: true);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('rooms-loading-skeleton')),
      findsOneWidget,
    );

    await harness.pump(rooms: [_room('a')]);
    await tester.pump(const Duration(milliseconds: 80));
    expect(_cardOpacity(tester, 'a'), lessThan(1));
    await tester.pumpAndSettle();
    expect(_cardOpacity(tester, 'a'), 1);
    expect(find.byKey(const ValueKey('rooms-loading-skeleton')), findsNothing);

    await harness.pump();
    await tester.pumpAndSettle();
    expect(find.text('No rooms live right now'), findsOneWidget);
    await harness.pump(selectedLanguage: 'fr');
    await tester.pump(const Duration(milliseconds: 80));
    // Fade-through keeps both empty reasons briefly instead of a hard swap.
    expect(find.byType(AnimatedSwitcher), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.textContaining('French'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('continue strip and history chips enter; join crossfades', (
    tester,
  ) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(rooms: [_room('a')]);
    await tester.pumpAndSettle();

    await harness.pump(
      rooms: [_room('a'), for (var i = 0; i < 10; i++) _room('r$i')],
      continueRoom: _room('a'),
      searchHistory: const ['travel', 'music'],
    );
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byKey(const ValueKey('rooms-continue-strip')), findsOneWidget);
    // History lives inside the expanded search, not on the main surface.
    expect(find.text('travel'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('rooms-search-toggle')));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('travel'), findsOneWidget);
    expect(find.text('music'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rooms-search-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rooms-loaded-search')), findsNothing);

    await harness.pump(rooms: [_room('a')], joiningRoomId: 'a');
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.text('Joining…'), findsWidgets);
    // Spinner is indeterminate: advance past the crossfade, not settle.
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.widgetWithText(FilledButton, 'Join'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('card press scales down and springs back', (tester) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(rooms: [_room('a')]);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('Room a')),
    );
    await tester.pump(const Duration(milliseconds: 120));
    final scale = tester.widget<AnimatedScale>(
      find
          .descendant(
            of: find.byKey(const ValueKey('live-discovery-room-a')),
            matching: find.byType(AnimatedScale),
          )
          .first,
    );
    expect(scale.scale, 0.98);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedScale>(
            find
                .descendant(
                  of: find.byKey(const ValueKey('live-discovery-room-a')),
                  matching: find.byType(AnimatedScale),
                )
                .first,
          )
          .scale,
      1,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce motion renders pill, filter and content at rest', (
    tester,
  ) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(loading: true, reduceMotion: true);
    await tester.pump();
    expect(
      find.byKey(const ValueKey('rooms-loading-skeleton')),
      findsOneWidget,
    );

    await harness.pump(
      rooms: [_room('b', language: 'fr')],
      selectedLanguage: 'fr',
      newRoomCount: 1,
      reduceMotion: true,
    );
    await tester.pump();
    expect(_cardOpacity(tester, 'b'), 1);
    final pill = find.byKey(const ValueKey('rooms-new-pill'));
    expect(pill, findsOneWidget);
    final scale = tester.widget<ScaleTransition>(
      find.ancestor(of: pill, matching: find.byType(ScaleTransition)).first,
    );
    expect(scale.scale.value, 1);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('simplified chrome: title, chips and list only', (tester) async {
    tester.view.physicalSize = const Size(320, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(
      rooms: [
        _room('a'),
        _room('b', language: 'fr'),
      ],
    );
    await tester.pumpAndSettle();

    // Full title, icon-only Create at phone width, no search/scope/sort/
    // clear chrome and no section headings.
    expect(find.text('Happening now'), findsWidgets);
    expect(find.text('Create room'), findsNothing);
    expect(find.byKey(const ValueKey('rooms-create-room')), findsOneWidget);
    expect(find.byKey(const ValueKey('rooms-search-toggle')), findsNothing);
    expect(find.byKey(const ValueKey('rooms-loaded-search')), findsNothing);
    expect(find.byType(SegmentedButton<bool>), findsNothing);
    expect(find.byKey(const ValueKey('rooms-sort')), findsNothing);
    expect(find.text('Best match'), findsNothing);
    expect(find.text('For you'), findsNothing);
    expect(find.byKey(const ValueKey('discovery-clear-filters')), findsNothing);
    expect(
      find.byKey(const ValueKey('discovery-language-all')),
      findsOneWidget,
    );

    // Search appears as an icon only once the list passes ten rooms.
    await harness.pump(rooms: [for (var i = 0; i < 11; i++) _room('r$i')]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rooms-search-toggle')), findsOneWidget);
    expect(find.byKey(const ValueKey('rooms-loaded-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('rooms-search-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('rooms-loaded-search')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty has one primary; daily prompt only when quiet', (
    tester,
  ) async {
    final harness = _Harness(tester);
    addTearDown(harness.dispose);
    await harness.pump(selectedLanguage: 'fr', notifyEnabled: false);
    await tester.pumpAndSettle();
    expect(find.text('No French rooms right now'), findsOneWidget);
    final start = find.byKey(const ValueKey('discovery-empty-create-room'));
    expect(start, findsOneWidget);
    expect(tester.widget(start), isA<FilledButton>());
    final notify = find.byKey(const ValueKey('discovery-empty-notify'));
    expect(notify, findsOneWidget);
    expect(tester.widget(notify), isA<TextButton>());
    expect(find.byType(DailyConversationCard), findsNothing);

    await harness.pump(canStartRoom: true);
    await tester.pumpAndSettle();
    expect(find.byType(DailyConversationCard), findsOneWidget);
    expect(start, findsNothing);

    await harness.pump(rooms: [_room('a')], canStartRoom: true);
    await tester.pumpAndSettle();
    expect(find.byType(DailyConversationCard), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
