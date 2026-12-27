import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_appearance.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  testWidgets('server timer reaches zero without inventing a result', (
    tester,
  ) async {
    var now = 1000;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ActivityCountdown(
            startedAt: 1000,
            endsAt: 16000,
            now: () => now,
            compact: false,
          ),
        ),
      ),
    );
    expect(find.text('0:15'), findsOneWidget);
    now = 11000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:05'), findsOneWidget);
    now = 16000;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:00'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      0,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('deadline alignment survives reconnect and clock correction', (
    tester,
  ) async {
    var now = 1000;
    var synchronized = true;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return ActivityCountdown(
                startedAt: 550,
                endsAt: 10550,
                now: () => now,
                synchronized: synchronized,
                compact: false,
              );
            },
          ),
        ),
      ),
    );
    expect(find.text('0:10'), findsOneWidget);
    now = 1550;
    await tester.pump(const Duration(milliseconds: 550));
    expect(find.text('0:09'), findsOneWidget);
    update(() => synchronized = false);
    await tester.pump();
    expect(find.text('Updating timer'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    now = 5550;
    update(() => synchronized = true);
    await tester.pump();
    expect(find.text('0:05'), findsOneWidget);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value,
      .5,
    );
    now = 10550;
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('Time elapsed'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('quiz review shows time without invented progress', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ActivityCountdown(
            endsAt: 6000,
            now: () => 1000,
            review: true,
            compact: false,
          ),
        ),
      ),
    );
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('0:05'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
