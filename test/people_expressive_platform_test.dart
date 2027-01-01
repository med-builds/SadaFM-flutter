import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoSheetRoute;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/dm_open_button.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/live_notifications_sheet.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  testWidgets(
    'iOS notification preference sheet exposes one Close and adaptive switch',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var enabled = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.build(
            Brightness.light,
            platform: TargetPlatform.iOS,
          ),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showLiveNotificationsSurface(
                  context,
                  (_) => StatefulBuilder(
                    builder: (context, setState) => LiveNotificationsContent(
                      child: LiveNotificationToggle(
                        memberName: 'Chadia',
                        enabled: enabled,
                        onChanged: (value) => setState(() => enabled = value),
                      ),
                    ),
                  ),
                ),
                child: const Text('Open alerts'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open alerts'));
      await tester.pumpAndSettle();
      final content = find.byType(LiveNotificationsContent);
      expect(
        ModalRoute.of(tester.element(content)),
        isA<CupertinoSheetRoute>(),
      );
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      expect(enabled, isTrue);
      expect(find.text('Close'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(content, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Material contact actions use actual Expressive small sizing and distinct shape',
    (tester) async {
      var opens = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.highContrastDark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Column(
              children: [
                DmContactButton(
                  name: 'Chadia',
                  greeting: true,
                  onPressed: () => opens++,
                ),
                DmContactButton(
                  name: 'Omar',
                  greeting: false,
                  onPressed: () => opens++,
                ),
              ],
            ),
          ),
        ),
      );
      final greeting = find.widgetWithText(FilledButton, 'Say hi');
      final message = find.widgetWithText(FilledButton, 'Message');
      expect(
        tester.widget<FilledButton>(greeting).style!.sizeVariant,
        ButtonSizeVariant.small,
      );
      expect(
        tester.widget<FilledButton>(greeting).style!.shapeVariant,
        ButtonShapeVariant.square,
      );
      expect(
        tester.widget<FilledButton>(message).style!.shapeVariant,
        ButtonShapeVariant.round,
      );
      expect(tester.getSize(greeting).height, greaterThanOrEqualTo(48));
      await tester.tap(greeting);
      await tester.tap(message);
      expect(opens, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
