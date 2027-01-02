import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/message_actions.dart';
import 'package:sadafm_mobile/design_system/reaction_feedback.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/dm_message_bubble.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  testWidgets('owned linked corrections expose copy and edit actions', (
    tester,
  ) async {
    final actions = <DmMessageAction>[];
    final message = DmMessage.fromJson({
      'id': 'correction',
      'conversationId': 'thread',
      'senderId': 'me',
      'clientMsgId': 'client',
      'kind': 'CORRECTION',
      'body': null,
      'correctedBody': 'I agree.',
      'deleted': false,
      'createdAt': '2026-12-19T00:00:00Z',
      'reactions': [],
      'reply': {
        'messageId': 'original',
        'snippet': 'I am agree.',
        'deleted': false,
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Center(
            child: DmMessageBubble(
              message: message,
              own: true,
              active: true,
              onAction: actions.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // No visible More button: long-press (or the semantics action) opens it.
    await tester.longPress(find.text('I agree.'));
    await tester.pumpAndSettle();
    expect(find.text('Copy'), findsOneWidget);
    expect(find.text('Edit message'), findsOneWidget);
    await tester.tap(find.text('Edit message'));
    await tester.pumpAndSettle();
    expect(actions, [DmMessageAction.edit]);
    expect(message.readableText, 'I agree.');
  });

  testWidgets('an ended session dismisses the shared menu without acting', (
    tester,
  ) async {
    final session = ValueNotifier(true);
    addTearDown(session.dispose);
    final picked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: SadaTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMessageActions(
                context: context,
                own: false,
                preview: const MessageActionPreview(
                  text: 'Comment',
                  own: false,
                ),
                selectedReaction: null,
                onReact: picked.add,
                primaryActions: const [],
                secondaryActions: const [],
                session: session,
                sessionIsCurrent: () => session.value,
              ),
              child: const Text('Open menu'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open menu'));
    await tester.pumpAndSettle();
    final palette = find.byKey(const ValueKey('message-reaction-palette'));
    expect(palette, findsOneWidget);
    session.value = false;
    await tester.pumpAndSettle();
    expect(palette, findsNothing);
    expect(picked, isEmpty);
    expect(find.text('Open menu').hitTestable(), findsOneWidget);
  });

  for (final locale in [const Locale('en'), const Locale('ar')]) {
    testWidgets('swipe to reply mirrors in ${locale.languageCode}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final actions = <DmMessageAction>[];
      final message = DmMessage.fromJson({
        'id': 'swipe',
        'conversationId': 'thread',
        'senderId': 'peer',
        'clientMsgId': 'client',
        'kind': 'TEXT',
        'body': 'Swipe this message to reply',
        'deleted': false,
        'createdAt': '2026-12-19T00:00:00Z',
        'reactions': [],
      });
      Future<void> show(bool active) => tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: SadaTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(36),
              child: DmMessageBubble(
                message: message,
                own: false,
                active: active,
                onAction: actions.add,
              ),
            ),
          ),
        ),
      );
      await show(true);
      await tester.pumpAndSettle();
      final bubble = find.text('Swipe this message to reply');
      final sign = locale.languageCode == 'ar' ? -1.0 : 1.0;
      await tester.drag(bubble, Offset(sign * -100, 0));
      await tester.pumpAndSettle();
      await tester.drag(bubble, Offset(sign * 28, 0));
      await tester.pumpAndSettle();
      await tester.drag(bubble, const Offset(0, 80));
      await tester.pumpAndSettle();
      expect(actions, isEmpty);

      final gesture = await tester.startGesture(tester.getCenter(bubble));
      await gesture.moveBy(Offset(sign * 88, 0));
      await tester.pump();
      expect(find.byIcon(Icons.reply), findsOneWidget);
      await gesture.moveBy(Offset(sign * -44, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      expect(find.byIcon(Icons.reply), findsNothing);

      await tester.drag(bubble, Offset(sign * 115, 0));
      await tester.pumpAndSettle();
      expect(actions, [DmMessageAction.reply]);
      expect(find.byIcon(Icons.reply), findsNothing);

      await show(false);
      await tester.pumpAndSettle();
      await tester.drag(bubble, Offset(sign * 115, 0));
      await tester.pumpAndSettle();
      expect(actions, [DmMessageAction.reply]);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('one narrow RTL panel supports long press and reactions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final picked = <String>[];
    final actions = <DmMessageAction>[];
    final message = DmMessage.fromJson({
      'id': 'one',
      'conversationId': 'thread',
      'senderId': 'peer',
      'clientMsgId': 'client',
      'kind': 'TEXT',
      'body': 'Hello',
      'deleted': false,
      'createdAt': '2026-12-19T00:00:00Z',
      'reactions': [],
    });

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: SadaTheme.light,
        home: Scaffold(
          body: Center(
            child: DmMessageBubble(
              message: message,
              own: false,
              active: true,
              selectedReaction: '👍',
              onReaction: picked.add,
              onAction: actions.add,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('Hello'));
    await tester.pumpAndSettle();
    final thumb = find.byKey(const ValueKey('message-reaction-👍'));
    final heart = find.byKey(const ValueKey('message-reaction-❤️'));
    expect(thumb.hitTestable(), findsOneWidget);
    expect(heart.hitTestable(), findsOneWidget);
    final palette = find.byKey(const ValueKey('message-reaction-palette'));
    final panel = find.byKey(const ValueKey('message-actions-menu'));
    expect(tester.getRect(palette).bottom, lessThan(tester.getRect(panel).top));
    expect(find.byType(MenuItemButton), findsWidgets);
    expect(tester.getRect(thumb).size.shortestSide, greaterThanOrEqualTo(48));
    final context = tester.element(thumb);
    final labels = AppLocalizations.of(context)!;
    final colors = context.colors;
    expect(tester.widget<IconButton>(thumb).isSelected, isTrue);
    // Selected state is a tonal fill with no outline.
    expect(
      tester.widget<IconButton>(thumb).style!.backgroundColor!.resolve({}),
      colors.primaryContainer,
    );
    expect(tester.widget<IconButton>(thumb).style!.side, isNull);
    ButtonStyle styleFor(String label) => tester
        .widget<MenuItemButton>(find.widgetWithText(MenuItemButton, label))
        .style!;
    expect(
      styleFor(labels.reply).overlayColor!.resolve({WidgetState.pressed}),
      colors.primary.withValues(alpha: .14),
    );
    expect(
      styleFor(labels.suggestCorrection).foregroundColor!.resolve({}),
      colors.tertiary,
    );
    expect(
      styleFor(labels.dmDeleteForMe).foregroundColor!.resolve({}),
      colors.error,
    );

    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(picked, ['❤️']);
    expect(thumb, findsNothing);
    expect(actions, isEmpty);

    await tester.longPress(find.text('Hello'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(thumb, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final reduce in [false, true]) {
    testWidgets(
      'inline DM reaction waits for state and respects reduced motion: $reduce',
      (tester) async {
        final requests = <String>[];
        Future<void> render({String? mine, bool third = false}) async {
          final message = DmMessage.fromJson({
            'id': 'reactions',
            'conversationId': 'thread',
            'senderId': 'peer',
            'clientMsgId': 'client',
            'kind': 'TEXT',
            'body': 'Hello',
            'deleted': false,
            'createdAt': '2026-12-19T00:00:00Z',
            'reactions': [
              {'userId': 'peer', 'emoji': '👏'},
              if (mine != null) {'userId': 'me', 'emoji': mine},
              if (third) {'userId': 'third', 'emoji': '👏'},
            ],
          });
          await tester.pumpWidget(
            MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: SadaTheme.light,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduce),
                child: child!,
              ),
              home: Scaffold(
                body: DmMessageBubble(
                  key: const ValueKey('reactions'),
                  message: message,
                  own: false,
                  active: true,
                  selectedReaction: mine,
                  onReaction: requests.add,
                  onAction: (_) {},
                ),
              ),
            ),
          );
        }

        await render();
        final chip = find.byType(SadaReactionChip);
        final scale = find.descendant(
          of: chip,
          matching: find.byType(ScaleTransition),
        );
        final chipButton = find.descendant(
          of: chip,
          matching: find.byType(InputChip),
        );
        expect(chip, findsOneWidget);
        expect(tester.getSize(chipButton).height, greaterThanOrEqualTo(48));
        expect(tester.widget<InputChip>(chipButton).selected, isFalse);
        await tester.tap(chipButton);
        await tester.pumpAndSettle();
        expect(requests, ['👏']);
        expect(scale, findsNothing);

        await render(mine: '👏'); // State arrives from the conversation owner.
        expect(tester.widget<InputChip>(chipButton).selected, isTrue);
        final bounds = tester.getRect(chipButton);
        expect(
          tester.widget<ScaleTransition>(scale).scale.value,
          reduce ? 1 : lessThan(1),
        );
        await tester.pumpAndSettle();
        expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
        expect(tester.getRect(chipButton), bounds);

        await render(mine: '👏', third: true);
        expect(tester.widget<ScaleTransition>(scale).scale.value, 1);
        expect(tester.binding.hasScheduledFrame, isFalse);
        await render(); // Removal has no animation or stale selection.
        expect(scale, findsNothing);
      },
    );
  }
}
