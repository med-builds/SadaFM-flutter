import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoAlertDialog, CupertinoDialogAction, CupertinoTextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/chats/data/dm_api.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/models/dm_text_constraints.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_composer_input.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

Map<String, Object?> _message({
  String client = 'submission',
  String conversation = 'chat',
  String kind = 'TEXT',
}) => {
  'id': 'message',
  'conversationId': conversation,
  'senderId': 'me',
  'clientMsgId': client,
  'kind': kind,
  'body': kind == 'CORRECTION' ? null : 'Hello world',
  if (kind == 'CORRECTION') 'correctedBody': 'I agree.',
  'createdAt': '2026-12-18T00:00:00Z',
  'deleted': false,
  'reactions': [],
};

DmApi _api(MockClient client) => DmApi(
  ApiClient(
    origin: Uri.https('users.test'),
    client: client,
    accessToken: () async => 'token',
  ),
);

void main() {
  test('DM sizes use UTF-16, visible text, and preserve words on single-line storage', () {
    expect(validDmText('😀' * 500, chatTextLimit), isTrue);
    expect(validDmText('😀' * 501, chatTextLimit), isFalse);
    expect(validDmText('😀' * 150, chatCorrectionLimit), isTrue);
    expect(validDmText('😀' * 151, chatCorrectionLimit), isFalse);
    expect(validDmText('\u3164\u200b', chatTextLimit), isFalse);
    expect(validDmText('مرحبا 👋', chatTextLimit), isTrue);
    expect(const DmDraft(text: '\u2800').hasContent, isTrue);
    expect(const DmDraft(text: '\u2800').canSend, isFalse);
    expect(
      const DmDraft(kind: 'CORRECTION', text: 'I agree.').canSend,
      isFalse,
    );
    expect(
      const DmDraft(
        kind: 'CORRECTION',
        text: 'I agree.',
        replyTo: 'original',
      ).canSend,
      isTrue,
    );
    final draft = const DmDraft(text: ' Hello\r\nworld\t! ').freeze();
    expect(draft.text, 'Hello world !');
    expect(identical(draft, draft.freeze()), isTrue);
    const previouslyFrozen = DmDraft(
      text: 'Hello\nworld',
      clientMsgId: 'submission',
    );
    expect(identical(previouslyFrozen, previouslyFrozen.freeze()), isTrue);
    expect(previouslyFrozen.text, 'Hello\nworld');
  });

  test('invalid messages never start a write', () async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('', 500);
    });
    addTearDown(client.close);
    final api = _api(client);
    await expectLater(
      api.send(
        'chat',
        const DmDraft(text: '\u3164', clientMsgId: 'submission'),
      ),
      throwsArgumentError,
    );
    await expectLater(
      api.send('chat', DmDraft(text: '😀' * 501, clientMsgId: 'submission')),
      throwsArgumentError,
    );
    await expectLater(api.report('message', '😀' * 33), throwsArgumentError);
    expect(requests, 0);
  });

  test('mismatched successful responses cannot confirm a message', () async {
    var response = _message(client: 'different');
    final client = MockClient((request) async {
      expect(jsonDecode(request.body)['clientMsgId'], 'submission');
      return http.Response(jsonEncode(response), 201);
    });
    addTearDown(client.close);
    final api = _api(client);
    const draft = DmDraft(text: 'Hello world', clientMsgId: 'submission');
    await expectLater(api.send('chat', draft), throwsFormatException);
    response = _message(conversation: 'different');
    await expectLater(api.send('chat', draft), throwsFormatException);
    response = _message(kind: 'CORRECTION');
    await expectLater(api.send('chat', draft), throwsFormatException);
    response = _message();
    expect((await api.send('chat', draft)).id, 'message');
  });

  test(
    'linked correction edits send correctedBody without rewriting the original',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'PATCH');
        expect(request.url.path, '/api/v1/dm/messages/message');
        expect(jsonDecode(request.body), {'correctedBody': 'I agree.'});
        return http.Response(jsonEncode(_message(kind: 'CORRECTION')), 200);
      });
      addTearDown(client.close);
      final edited = await _api(client)
          .edit('message', 'I\nagree.', correction: true);
      expect(edited.linkedCorrection, isTrue);
      expect(edited.correctedBody, 'I agree.');
    },
  );

  testWidgets(
    'composer keeps invisible and composing text without sending it',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final sent = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ChatComposerInput(
              controller: controller,
              hint: 'Write a message',
              maxLength: chatTextLimit,
              onSend: () => sent.add(controller.text),
            ),
          ),
        ),
      );
      final field = find.byKey(const ValueKey('dm-composer'));
      final send = find.byKey(const ValueKey('dm-send'));
      final button = find.descendant(
        of: send,
        matching: find.byType(IconButton),
      );
      await tester.enterText(field, '\u200b\u3164');
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(button).onPressed, isNull);
      expect(controller.text, '\u200b\u3164');
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'Bonjour',
          selection: TextSelection.collapsed(offset: 7),
          composing: TextRange(start: 0, end: 7),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<IconButton>(button).onPressed, isNull);
      await tester.enterText(field, '😀' * 501);
      await tester.pumpAndSettle();
      expect(controller.text, '😀' * 500);
      expect(find.text('1,000/1,000'), findsOneWidget);
      await tester.enterText(field, 'Hello\nworld');
      await tester.pumpAndSettle();
      await tester.tap(send);
      expect(sent, ['Hello\nworld']);
    },
  );

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('native correction editor validates on $platform', (
      tester,
    ) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: SadaTheme.build(Brightness.light, platform: platform),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showAdaptiveDialog<String>(
                    context: context,
                    builder: (_) => const ChatTextDialog(
                      title: 'Correction',
                      fieldLabel: 'Corrected sentence',
                      actionLabel: 'Save',
                      initial: 'I am agree.',
                      maxLength: chatCorrectionLimit,
                      requireChange: true,
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final ios = platform == TargetPlatform.iOS;
      final field = ios
          ? find.byType(CupertinoTextField)
          : find.byType(TextField);
      final save = ios
          ? find.widgetWithText(CupertinoDialogAction, 'Save')
          : find.widgetWithText(FilledButton, 'Save');
      bool enabled() => ios
          ? tester.widget<CupertinoDialogAction>(save).onPressed != null
          : tester.widget<FilledButton>(save).onPressed != null;
      if (ios) expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      expect(enabled(), isFalse);
      await tester.enterText(field, '\u200b\u3164');
      await tester.pumpAndSettle();
      expect(enabled(), isFalse);
      await tester.enterText(field, '😀' * 151);
      await tester.pumpAndSettle();
      final controller = ios
          ? tester.widget<CupertinoTextField>(field).controller!
          : tester.widget<TextField>(field).controller!;
      expect(controller.text, '😀' * 150);
      expect(find.text('300/300'), findsOneWidget);
      await tester.enterText(field, 'I\nagree.');
      await tester.pumpAndSettle();
      expect(enabled(), isTrue);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(result, 'I agree.');
    });
  }
}
