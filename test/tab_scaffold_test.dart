import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/keyboard_visibility.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/layout/tab_scaffold.dart';

void main() {
  testWidgets(
    'tab content and room player survive keyboard and rail transitions',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.light.copyWith(platform: TargetPlatform.android),
          home: SadaTabScaffold(
            selectedIndex: 0,
            destinations: [
              for (final label in [
                'Rooms',
                'People',
                'Chats',
                'Alerts',
                'Profile',
              ])
                (
                  label: label,
                  hint: null,
                  icon: const Icon(Icons.circle_outlined),
                  selectedIcon: const Icon(Icons.circle),
                ),
            ],
            onSelect: (_) {},
            createLabel: 'Create room',
            onCreate: () {},
            chatBadge: 0,
            alertBadge: 0,
            roomBar: (compact, includeBottomInset) =>
                Text(compact ? 'Compact player' : 'Player'),
            body: Builder(
              builder: (context) => Column(
                children: [
                  Text(
                    SadaKeyboardVisibility.visibleOf(context)
                        ? 'Keyboard visible'
                        : 'Keyboard hidden',
                  ),
                  const TextField(key: ValueKey('tab-draft')),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byType(NavigationRail), findsNothing);
      final editor = find.byKey(const ValueKey('tab-draft'));
      await tester.enterText(editor, 'Unsent draft');
      final editable = tester.state<EditableTextState>(
        find.byType(EditableText),
      );

      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      // Keyboard hides Create only; the tab bar stays.
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Keyboard visible'), findsOneWidget);
      expect(find.text('Compact player'), findsOneWidget);

      tester.view.physicalSize = const Size(920, 820);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('Player'), findsOneWidget);
      expect(
        tester.state<EditableTextState>(find.byType(EditableText)),
        same(editable),
      );
      expect(find.text('Unsent draft'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('same-tab re-tap pops to root, then scrolls to top', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light.copyWith(platform: TargetPlatform.android),
        home: StatefulBuilder(
          builder: (context, setState) => SadaTabScaffold(
            selectedIndex: selected,
            destinations: [
              for (final label in ['Rooms', 'People', 'Chats'])
                (
                  label: label,
                  hint: null,
                  icon: const Icon(Icons.circle_outlined),
                  selectedIcon: const Icon(Icons.circle),
                ),
            ],
            onSelect: (index) => setState(() => selected = index),
            createLabel: 'Create room',
            onCreate: () {},
            chatBadge: 0,
            alertBadge: 0,
            roomBar: (_, _) => const SizedBox.shrink(),
            body: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (context) => ListView(
                  controller: controller,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const Text('Detail'),
                        ),
                      ),
                      child: const Text('Open detail'),
                    ),
                    for (var i = 0; i < 40; i++)
                      SizedBox(height: 60, child: Text('Row $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open detail'));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsOneWidget);

    // Re-tap selected tab: pop branch to root.
    await tester.tap(find.text('Rooms'));
    await tester.pumpAndSettle();
    expect(find.text('Detail'), findsNothing);
    expect(find.text('Open detail'), findsOneWidget);

    // At root: re-tap scrolls to top.
    controller.jumpTo(600);
    await tester.pump();
    await tester.tap(find.text('Rooms'));
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(tester.takeException(), isNull);
  });
}
