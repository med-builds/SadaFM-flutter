import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_appearance.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_answer_option.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_result_summary.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  testWidgets('six game identities use different native Material shapes', (
    tester,
  ) async {
    const codes = [
      'HOT_SEAT',
      'QUIZ_ROUND',
      'WORD_CHALLENGE',
      'TWO_TRUTHS',
      'FINISH_SENTENCE',
      'POLL',
    ];
    expect(codes.map(activityGlyphShape).toSet(), hasLength(6));
    for (final mode in [Brightness.light, Brightness.dark]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.build(mode, contrast: SadaContrast.high),
          home: Scaffold(
            body: Wrap(
              children: [for (final code in codes) ActivityGlyph(code: code)],
            ),
          ),
        ),
      );
      expect(find.byType(ActivityGlyph), findsNWidgets(6));
      for (final code in codes) {
        final glyph = find.byWidgetPredicate(
          (w) => w is ActivityGlyph && w.code == code,
        );
        final decoration =
            tester
                    .widget<DecoratedBox>(
                      find.descendant(
                        of: glyph,
                        matching: find.byType(DecoratedBox),
                      ),
                    )
                    .decoration
                as ShapeDecoration;
        expect(decoration.shape, isA<MaterialShapeBorder>());
        final context = tester.element(glyph);
        final tone = activityAccent(code).colors(Theme.of(context).colorScheme);
        expect(decoration.color, tone.onContainer);
      }
    }
  });

  testWidgets('inline choice shape changes only on confirmed selection', (
    tester,
  ) async {
    int? selected;
    int? pending;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.build(
          Brightness.light,
          platform: TargetPlatform.android,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return InlineRoomChoices(
                options: const ['Break the ice', 'Hit the road'],
                selectedIndex: selected,
                pendingIndex: pending,
                poll: false,
                onVote: (index) => update(() => pending = index),
              );
            },
          ),
        ),
      ),
    );
    final option = find.byKey(const ValueKey('activity-answer-0'));
    OutlinedButton button() => tester.widget<OutlinedButton>(option);
    expect(button().style!.shape!.resolve({}), SadaShapes.connectedTop);
    expect(tester.getSize(option).height, greaterThanOrEqualTo(48));
    await tester.tap(option);
    await tester.pump();
    expect(button().isSelected, isFalse);
    expect(button().style!.shape!.resolve({}), SadaShapes.connectedTop);
    update(() {
      selected = 0;
      pending = null;
    });
    await tester.pumpAndSettle();
    expect(button().isSelected, isTrue);
    expect(button().style!.shape!.resolve({}), SadaShapes.pill);
    expect(button().onPressed, isNull);
  });

  testWidgets('confirmed result is readable at 200% RTL and reduced motion', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.build(Brightness.dark, contrast: SadaContrast.high),
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(2),
            disableAnimations: true,
            highContrast: true,
          ),
          child: const Scaffold(
            body: ActivityResultSummary(
              correct: true,
              points: 125,
              totalVotes: 10,
              correctCount: 7,
            ),
          ),
        ),
      ),
    );
    final result = find.byKey(const ValueKey('activity-result-summary'));
    expect(result, findsOneWidget);
    final animation = tester.widget<TweenAnimationBuilder<double>>(
      find.descendant(
        of: result,
        matching: find.byType(TweenAnimationBuilder<double>),
      ),
    );
    expect(animation.duration, Duration.zero);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact activity retains full-width Arabic prompt and controls',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        var opened = 0;
        var standings = 0;
        var switched = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: SadaTheme.build(
              Brightness.dark,
              contrast: SadaContrast.high,
              platform: platform,
            ),
            locale: const Locale('ar'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
                highContrast: true,
              ),
              child: Scaffold(
                body: Align(
                  alignment: Alignment.topCenter,
                  child: RoomActivityPeek(
                    code: 'WORD_CHALLENGE',
                    title: 'تحدي الكلمات',
                    detail: 'اكتب الكلمة الصحيحة قبل انتهاء الوقت',
                    primaryActionLabel: 'اكتب إجابتك',
                    onPrimaryAction: () {},
                    onOpen: () => opened++,
                    onStandings: () => standings++,
                    countdown: ActivityCountdown(
                      endsAt: 16000,
                      now: () => 1000,
                    ),
                    alternate: RoomActivitySwitch(
                      key: const ValueKey('compact-alternate'),
                      code: 'POLL',
                      label: 'تصويت',
                      onPressed: () => switched++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final prompt = find.byKey(const ValueKey('room-activity-prompt'));
        expect(tester.getSize(prompt).width, greaterThanOrEqualTo(280));
        expect(
          find.byKey(const ValueKey('room-activity-accessories')),
          findsOneWidget,
        );
        for (final key in [
          'room-expand-activity',
          'room-activity-standings',
          'compact-alternate',
        ]) {
          final control = find.byKey(ValueKey(key));
          expect(control.hitTestable(), findsOneWidget);
          expect(tester.getSize(control).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(control).height, greaterThanOrEqualTo(48));
          await tester.tap(control);
          await tester.pump();
        }
        expect((opened, standings, switched), (1, 1, 1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
