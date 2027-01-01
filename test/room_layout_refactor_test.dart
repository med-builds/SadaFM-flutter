import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_game_stage_rail.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_speaking_ring.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/stage_layout.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_adaptive_layout.dart';

void main() {
  test('activity shortcut leaves room for voice and text at all widths', () {
    bool fits(
      double width, {
      bool keyboard = false,
      bool large = false,
      bool returnAction = false,
    }) => roomActivityFitsDock(
      width: width,
      keyboardOpen: keyboard,
      largeText: large,
      hasReturnAction: returnAction,
    );
    expect(fits(304), isFalse);
    expect(fits(358), isTrue);
    expect(fits(358, returnAction: true), isFalse);
    expect(fits(358, large: true), isFalse);
    expect(fits(600, large: true, returnAction: true), isTrue);
    expect(fits(840, keyboard: true), isFalse);
  });

  test('activity reserves readable conversation without crowding the game', () {
    expect(roomActivityCommentsReserve(180, 14), 0);
    expect(roomActivityCommentsReserve(200, 14), 72);
    expect(roomActivityCommentsReserve(210, 28), 0);
    expect(roomActivityCommentsReserve(250, 28), greaterThanOrEqualTo(80));
    expect(roomActivityCommentsReserve(800, 14), 135);
  });

  test('activity stage reserves a real slot for extra speakers', () {
    for (final count in [1, 2, 4, 8, 10, 12]) {
      for (final width in [96.0, 196.0, 244.0, 304.0, 358.0, 560.0]) {
        final visible = gameStagePreviewCount(width, count);
        final slots = visible + (visible < count ? 1 : 0);
        expect(visible, greaterThan(0));
        expect(visible, lessThanOrEqualTo(count));
        expect(
          slots,
          lessThanOrEqualTo(
            width >= 560 ? 12 : (width / 28).floor().clamp(2, 9),
          ),
        );
      }
    }
    expect(gameStagePreviewCount(196, 8), 6);
    expect(gameStagePreviewCount(304, 12), 8);
    expect(gameStagePreviewCount(560, 12), 12);
  });

  testWidgets(
    'crowded game roster identifies speakers and prioritizes the viewer timer without moving seats',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        var opened = 0;
        final roster = find.byKey(const ValueKey('room-game-stage-roster'));
        final status = find.byKey(const ValueKey('room-game-stage-status'));
        final featured = find.byKey(const ValueKey('room-game-stage-featured'));
        final timer = find.byKey(const ValueKey('room-game-stage-micro-mic'));
        final timedSpeaker = find.byKey(
          const ValueKey('room-game-stage-timed-speaker'),
        );
        final first = find.byKey(const ValueKey('room-game-speaker-0'));

        for (final (width, count) in [
          (304.0, 8),
          (304.0, 10),
          (358.0, 12),
          (560.0, 12),
        ]) {
          Future<void> render({
            bool speaking = true,
            int? remaining = 8,
            bool otherTimer = true,
            bool turn = false,
            Locale locale = const Locale('en'),
          }) async {
            tester.platformDispatcher.textScaleFactorTestValue =
                locale.languageCode == 'ar' ? 1.25 : 1;
            await tester.pumpWidget(
              MaterialApp(
                locale: locale,
                theme: SadaTheme.light,
                darkTheme: SadaTheme.dark,
                themeMode: locale.languageCode == 'ar'
                    ? ThemeMode.dark
                    : ThemeMode.light,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: width,
                      child: RoomGameStageRail(
                        people: [
                          for (var index = 0; index < count; index++)
                            RoomGameStagePerson(
                              id: '$index',
                              name: 'Speaker $index',
                              host: index == 0,
                              moderator: index == 1,
                              speaking:
                                  index == 2 ||
                                  (speaking && index == count - 1),
                              hostMuted: index == 2,
                              muted: false,
                              turn: turn && index == count - 1,
                              seconds: index == 1
                                  ? remaining
                                  : index == 2 && otherTimer
                                  ? 22
                                  : null,
                            ),
                        ],
                        capacity: count,
                        currentUserId: '1',
                        audienceCount: 20,
                        onStage: () => opened++,
                        onAudience: () {},
                      ),
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }

          await render();
          final position = tester.getTopLeft(first);
          final statusRect = tester.getRect(status);
          expect(tester.getSize(roster).height, greaterThanOrEqualTo(48));
          expect(
            tester.widget<Text>(featured).data,
            'Speaker ${count - 1} · Speaking',
          );
          expect(tester.widget<Text>(timedSpeaker).data, 'Speaker 1');
          expect(tester.widget<RoomShortTurnBadge>(timer).seconds, 8);
          expect(
            find.bySemanticsLabel(RegExp('Speaker ${count - 1}, Speaking')),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('Speaker 2, Muted by host')),
            findsOneWidget,
          );
          await render(remaining: 0);
          expect(tester.widget<RoomShortTurnBadge>(timer).seconds, 0);
          await render(remaining: null);
          expect(tester.widget<RoomShortTurnBadge>(timer).seconds, 22);
          await render(speaking: false, remaining: null, otherTimer: false);
          expect(featured, findsNothing);
          expect(timer, findsNothing);
          expect(find.text('See all speakers'), findsOneWidget);
          expect(tester.getTopLeft(first), position);
          expect(tester.getRect(status), statusRect);
          await render(speaking: false, turn: true);
          expect(
            tester.widget<Text>(featured).data,
            contains('Speaker ${count - 1}'),
          );
          await render(locale: const Locale('fr'));
          expect(featured, findsOneWidget);
          await render(locale: const Locale('ar'));
          expect(featured, findsOneWidget);
          expect(tester.getSize(roster).width, lessThanOrEqualTo(width));
          expect(tester.getSize(roster).height, greaterThanOrEqualTo(48));
          await tester.tap(roster);
          await tester.pump();
        }
        expect(opened, 4);
      } finally {
        semantics.dispose();
      }
    },
  );

  test('game stage budget includes the stable status line', () {
    RoomStageFit fit(double height) => fitRoomStage(
      paneWidth: 304,
      paneHeight: height,
      speakers: 12,
      textSize: 16,
      largeText: false,
      keyboardOpen: false,
      split: true,
      hasActivityPeek: false,
      gameMode: true,
    );
    final budget = 112 + gameStageStatusHeight(16);
    expect(fit(budget - 1).grid, isFalse);
    expect(fit(budget - 1).summary, isTrue);
    expect(fit(budget).grid, isTrue);
    expect(gameStageStatusHeight(32), greaterThan(gameStageStatusHeight(16)));
  });

  test('room panes use local width, preserve a readable gutter, and cap wide content', () {
    RoomLayoutMetrics layout(
      double width, {
      double height = 800,
      bool largeText = false,
    }) => roomLayoutMetrics(
      width: width,
      windowHeight: height,
      largeText: largeText,
    );

    expect(layout(320), (split: false, inset: 8.0, paneWidth: 304.0));
    expect(layout(390), (split: false, inset: 16.0, paneWidth: 358.0));
    expect(layout(600).split, isFalse);
    expect(layout(600, height: 480).split, isTrue);
    expect(layout(600, height: 480, largeText: true).split, isFalse);
    expect(layout(839).split, isFalse);
    expect(layout(840), (split: true, inset: 24.0, paneWidth: 384.0));
    expect(layout(840, largeText: true).split, isFalse);
    expect(layout(1024, largeText: true).split, isFalse);
    expect(layout(1200, largeText: true).split, isTrue);
    expect(layout(1600), (split: true, inset: 160.0, paneWidth: 628.0));
  });

  test(
    'stage geometry fits crowded rooms at narrow and regular phone widths',
    () {
      for (final speakers in [8, 10, 12]) {
        expect(stageColumnCount(304, speakers, false), 3);
        expect(stageColumnCount(366, speakers, false), 4);
        expect(stageColumnCount(304, speakers, true), 2);
      }
    },
  );

  test('shared stage metrics keep one to twelve seats within a local pane', () {
    for (final width in [96.0, 244.0, 304.0, 366.0, 632.0]) {
      for (final count in [1, 2, 3, 4, 5, 6, 8, 10, 12]) {
        for (final largeText in [false, true]) {
          final grid = stageTileMetrics(width, count, largeText);
          final compact = stageTileMetrics(
            width,
            count,
            largeText,
            compact: true,
          );
          expect(grid.width, lessThanOrEqualTo(width));
          expect(grid.radius * 2, lessThanOrEqualTo(grid.width));
          expect(grid.previewLimit, compact.previewLimit * 2);
          expect(grid.width, compact.width);
          expect(grid.radius, compact.radius);
        }
      }
    }
  });

  test(
    'prioritizes both readable comments and a speaker over an activity peek',
    () {
      RoomStageFit fit(double height, {bool keyboard = false}) => fitRoomStage(
        paneWidth: 296,
        paneHeight: height,
        speakers: 12,
        textSize: 16,
        largeText: false,
        keyboardOpen: keyboard,
        split: false,
        hasActivityPeek: true,
      );
      expect(fit(190).summary, isTrue);
      expect(fit(190).activityPeek, isFalse);
      expect(fit(580).grid, isTrue);
      expect(fit(580).activityPeek, isTrue);
      final keyboard = fit(142, keyboard: true);
      expect(keyboard.summary, isTrue);
      expect(keyboard.activityPeek, isFalse);
      expect(keyboard.grid, isFalse);
      expect(keyboard.summaryWithAudience, isFalse);
      expect(fit(90, keyboard: true).summary, isFalse);
    },
  );

  test('stacked activity accessories reserve space before the stage', () {
    RoomStageFit fit(bool stacked) => fitRoomStage(
      paneWidth: 320,
      paneHeight: 250,
      speakers: 12,
      textSize: 16,
      largeText: false,
      keyboardOpen: false,
      split: false,
      hasActivityPeek: true,
      activityAccessoryRow: stacked,
      gameMode: true,
    );
    expect(fit(false).activityPeek, isTrue);
    expect(fit(true).activityPeek, isFalse);
    expect(fit(true).summary, isTrue);
  });

  test('inline activity spends only surplus room space', () {
    RoomStageFit fit(double height, {bool keyboard = false}) => fitRoomStage(
      paneWidth: 400,
      paneHeight: height,
      speakers: 4,
      textSize: 16,
      largeText: false,
      keyboardOpen: keyboard,
      split: false,
      hasActivityPeek: true,
      inlineActivityHeight: 144,
    );
    expect(fit(620).activityInline, isTrue);
    expect(fit(620).grid, isTrue);
    expect(fit(320).activityInline, isFalse);
    expect(fit(620, keyboard: true).activityInline, isFalse);
  });
}
