import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/context_menu.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_inbox_controls.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_inbox_row.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_composer_input.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      'native chat controls remain usable in narrow RTL large text on $platform',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final search = TextEditingController();
        final draft = TextEditingController();
        addTearDown(search.dispose);
        addTearDown(draft.dispose);
        var selected = 0;
        var searched = '';
        var opens = 0;
        var sends = 0;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: SadaTheme.build(
              Brightness.dark,
              platform: platform,
              highContrast: true,
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  final l = AppLocalizations.of(context)!;
                  return ListView(
                    children: [
                      ChatInboxControls(
                        hint: l.searchChats,
                        controller: search,
                        onSearch: (value) => searched = value,
                        filters: [l.all, l.unread, l.requests, l.dmArchived],
                        selected: selected,
                        onSelect: (value) => setState(() => selected = value),
                      ),
                      ChatInboxRow(
                        name: 'Chadia',
                        preview: 'Hello there and welcome to the room',
                        request: true,
                        unread: true,
                        unreadCount: 3,
                        pinned: true,
                        muted: true,
                        time: DateTime(2026, 12, 22),
                        menuItems: [
                          SadaMenuAction(
                            icon: Icons.archive,
                            label: l.dmArchived,
                            onPressed: () {},
                          ),
                        ],
                        onTap: () => opens++,
                      ),
                      ChatComposerInput(
                        controller: draft,
                        hint: l.write,
                        maxLength: 500,
                        onSend: () => sends++,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SearchBar), findsOneWidget);
        expect(find.byType(ChoiceChip), findsNWidgets(4));
        expect(find.byType(ListTile), findsOneWidget);
        final filter = find.byKey(const ValueKey('chat-inbox-tab-1'));
        await tester.tap(filter);
        await tester.pumpAndSettle();
        expect(tester.widget<ChoiceChip>(filter).selected, isTrue);
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('chat-inbox-tab-0')),
              )
              .selected,
          isFalse,
        );
        await tester.enterText(find.byType(SearchBar), 'Chadia');
        await tester.pumpAndSettle();
        expect(searched, 'Chadia');
        final strings = AppLocalizations.of(tester.element(filter))!;
        await tester.tap(find.byTooltip(strings.clearSearch));
        await tester.pumpAndSettle();
        expect(searched, '');
        await tester.ensureVisible(find.text('Chadia'));
        await tester.tap(find.text('Chadia'));
        await tester.pumpAndSettle();
        expect(opens, 1);
        final field = find.byKey(const ValueKey('dm-composer'));
        await tester.ensureVisible(field);
        await tester.enterText(field, 'مرحبا');
        await tester.pumpAndSettle();
        final send = find.byKey(const ValueKey('dm-send'));
        await tester.ensureVisible(send);
        await tester.pumpAndSettle();
        expect(tester.getSize(send).shortestSide, greaterThanOrEqualTo(48));
        await tester.tap(send);
        expect(sends, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'native Expressive idle to send uses one slot and preserves draft',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final draft = TextEditingController();
      addTearDown(draft.dispose);
      var sent = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: ValueListenableBuilder(
                valueListenable: draft,
                builder: (_, value, _) => ChatComposerInput(
                  controller: draft,
                  hint: 'Write a message',
                  maxLength: 1000,
                  idleAction: value.text.isEmpty
                      ? ChatComposerAction(
                          key: const ValueKey('dm-send'),
                          label: 'Record',
                          icon: Icons.mic,
                          onPressed: () {},
                          tonal: true,
                        )
                      : null,
                  onSend: value.text.isEmpty ? null : () => sent++,
                ),
              ),
            ),
          ),
        ),
      );
      final slot = find.byKey(const ValueKey('dm-send'));
      final control = find.descendant(
        of: slot,
        matching: find.byType(IconButton),
      );
      expect(
        tester.widget<IconButton>(control).style!.shapeVariant,
        ButtonShapeVariant.square,
      );
      final openingRect = tester.getRect(slot);
      await tester.enterText(
        find.byKey(const ValueKey('dm-composer')),
        'Bonjour',
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<IconButton>(control).style!.shapeVariant,
        ButtonShapeVariant.round,
      );
      expect(tester.getRect(slot), openingRect);
      expect(draft.text, 'Bonjour');
      expect(sent, 0);
      await tester.tap(slot);
      expect(sent, 1);
      expect(tester.takeException(), isNull);
    },
  );
}
