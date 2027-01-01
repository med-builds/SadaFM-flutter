import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_game_stage_rail.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  for (final width in [320.0, 390.0, 430.0]) {
    testWidgets(
      'eight confirmed speakers stay in one reachable game stage row at ${width}dp',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var opens = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: RoomGameStageRail(
                  people: [
                    for (var i = 0; i < 8; i++)
                      RoomGameStagePerson(
                        id: 'member-$i',
                        name: 'Member $i',
                        host: i == 0,
                        moderator: false,
                        speaking: false,
                        muted: true,
                      ),
                  ],
                  capacity: 8,
                  audienceCount: 11,
                  onStage: () => opens++,
                  onAudience: () {},
                ),
              ),
            ),
          ),
        );
        final rects = [
          for (var i = 0; i < 8; i++)
            tester.getRect(find.byKey(ValueKey('room-game-speaker-member-$i'))),
        ];
        expect(rects.map((r) => r.top).toSet(), hasLength(1));
        expect(rects.every((r) => r.left >= 0 && r.right <= width), isTrue);
        final roster = find.byKey(const ValueKey('room-game-stage-roster'));
        expect(tester.getSize(roster).height, greaterThanOrEqualTo(48));
        await tester.tap(roster);
        expect(opens, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
