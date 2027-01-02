import 'dart:async';
import 'dart:convert';

import 'package:sadafm_mobile/design_system/context_menu.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/resume_gate.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/data/notebook_api.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/notebook_api_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/screens/notebook_screen.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/notebook_save_word_button.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

const _saved = {
  'id': 'web-entry',
  'word': 'All aboard',
  'clue': 'A call to passengers',
  'categoryLabel': 'Word Clue',
  'languageCode': 'en',
  'personalNote': 'Keep my web note',
  'savedAt': 1,
  'reviewedAt': null,
};

class _Session extends AccountSession {
  @override
  Future<String?> build() async => 'account-a';

  void changeAccount() => state = const AsyncData('account-b');
}

NotebookApi _api(
  Future<http.Response> Function(http.Request) handler, {
  bool conditional = false,
}) => NotebookApi(
  ApiClient(
    origin: Uri.https('api.example.com'),
    client: MockClient(handler),
    accessToken: () async => 'test-account-token',
  ),
  supportsConditionalWrites: () => conditional,
);

void main() {
  const revision = '12345678-1234-1234-1234-123456789abc';

  test('atomic create-only saves use one request and preserve existing server note', () async {
    final methods = <String>[];
    final api = _api((request) async {
      methods.add(request.method);
      expect(request.method, 'PUT');
      final body = jsonDecode(request.body);
      expect(body['createOnly'], isTrue);
      expect(body.containsKey('expectedRevision'), isFalse);
      return http.Response(jsonEncode({..._saved, 'revision': revision}), 200);
    }, conditional: true);
    final result = await api.saveWordClue('All aboard', 'Replacement', 'en');
    expect(result.id, 'web-entry');
    expect(result.personalNote, 'Keep my web note');
    expect(result.revision, revision);
    expect(methods, ['PUT']);
  });

  test(
    'conditional notebook edit supplies fresh revision and exposes conflict',
    () async {
      final methods = <String>[];
      final api = _api((request) async {
        methods.add(request.method);
        if (request.method == 'GET') {
          return http.Response(
            jsonEncode([
              {..._saved, 'revision': revision},
            ]),
            200,
          );
        }
        expect(jsonDecode(request.body)['expectedRevision'], revision);
        return http.Response(
          '{"type":"urn:SadaFM:user:problem:notebook-entry-changed"}',
          409,
        );
      });
      await expectLater(
        api.edit(
          NotebookEntry.fromJson(_saved),
          word: 'All aboard',
          clue: 'A call to passengers',
          note: 'New note',
        ),
        throwsA(isA<NotebookEditConflict>()),
      );
      expect(methods, ['GET', 'PUT']);
    },
  );

  test(
    'uses the private account notebook and does not overwrite existing words',
    () async {
      final api = _api((request) async {
        expect(request.url.path, '/api/v1/users/me/notebook');
        expect(request.method, 'GET');
        expect(request.headers['authorization'], 'Bearer test-account-token');
        return http.Response(jsonEncode([_saved]), 200);
      });
      final entry = await api.saveWordClue('all aboard ', 'New clue', 'fr');
      expect(entry.id, 'web-entry');
      expect(entry.personalNote, 'Keep my web note');
      expect(entry.languageCode, 'en');
    },
  );

  test(
    'notebook rejects UTF-16 overflow and invisible content before HTTP',
    () async {
      var calls = 0;
      final api = _api((_) async {
        calls++;
        return http.Response('[]', 200);
      });
      final entry = NotebookEntry.fromJson(_saved);
      expect(validNotebookText('😀' * 60, notebookWordLimit), isTrue);
      expect(validNotebookText('😀' * 61, notebookWordLimit), isFalse);
      expect(
        () => api.saveWordClue('\u200B', 'Clue', 'en'),
        throwsArgumentError,
      );
      expect(
        () => api.saveWordClue('Word', '😀' * 151, 'en'),
        throwsArgumentError,
      );
      expect(
        () => api.saveWordClue('Word', 'Clue', 'invalid language'),
        throwsArgumentError,
      );
      await expectLater(
        api.edit(entry, word: 'Word', clue: '', note: '😀' * 251),
        throwsArgumentError,
      );
      await expectLater(
        api.edit(entry, word: 'Word', clue: '\u2800', note: ''),
        throwsArgumentError,
      );
      expect(calls, 0);
    },
  );

  test(
    'normalized control characters cannot cause a redundant notebook write',
    () async {
      final api = _api((request) async {
        expect(request.method, 'GET');
        return http.Response(jsonEncode([_saved]), 200);
      });
      final entry = await api.saveWordClue(
        'All\u200B aboard',
        'New clue',
        'en',
      );
      expect(entry.personalNote, 'Keep my web note');
    },
  );

  test('saves a new reveal with the verified PUT contract', () async {
    final methods = <String>[];
    final api = _api((request) async {
      methods.add(request.method);
      if (request.method == 'GET') return http.Response('[]', 200);
      expect(request.url.pathSegments.take(5), [
        'api',
        'v1',
        'users',
        'me',
        'notebook',
      ]);
      final id = request.url.pathSegments.last;
      expect(id, matches(RegExp(r'^[A-Za-z0-9_-]+$')));
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      expect(body['word'], 'All aboard');
      expect(body['clue'], 'A call to passengers');
      expect(body['categoryLabel'], 'Word Clue');
      expect(body['languageCode'], 'en');
      expect(body.containsKey('id'), isFalse);
      return http.Response(jsonEncode({...body, 'id': id}), 200);
    });
    final entry = await api.saveWordClue(
      ' All aboard ',
      'A call to passengers',
      'en',
    );
    expect(entry.word, 'All aboard');
    expect(methods, ['GET', 'PUT']);
  });

  test(
    'concurrent saves share one request and recover a lost PUT response',
    () async {
      final first = Completer<http.Response>();
      final methods = <String>[];
      final api = _api((request) async {
        methods.add(request.method);
        if (methods.length == 1) return first.future;
        if (request.method == 'PUT') return http.Response('', 503);
        return http.Response(jsonEncode([_saved]), 200);
      });
      final a = api.saveWordClue('All aboard', 'Clue A', 'en');
      final b = api.saveWordClue(' all aboard ', 'Clue B', 'fr');
      expect(identical(a, b), isTrue);
      first.complete(http.Response('[]', 200));
      final values = await Future.wait([a, b]);
      expect(values.map((entry) => entry.personalNote), [
        'Keep my web note',
        'Keep my web note',
      ]);
      expect(methods, ['GET', 'PUT', 'GET']);
    },
  );

  test(
    'editing one field preserves the current note and review timestamp',
    () async {
      final reviewed = DateTime.now().millisecondsSinceEpoch;
      final latest = {
        ..._saved,
        'personalNote': 'Edited on web',
        'reviewedAt': reviewed,
      };
      final methods = <String>[];
      final api = _api((request) async {
        methods.add(request.method);
        if (request.method == 'GET') {
          return http.Response(jsonEncode([latest]), 200);
        }
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['reviewedAt'], reviewed);
        expect(body['personalNote'], 'Edited on web');
        expect(body['word'], 'All aboard!');
        return http.Response(jsonEncode({...body, 'id': 'web-entry'}), 200);
      });
      final entry = await api.edit(
        NotebookEntry.fromJson(_saved),
        word: 'All aboard!',
        clue: 'A call to passengers',
        note: 'Keep my web note',
      );
      expect(entry.personalNote, 'Edited on web');
      expect(entry.reviewedAt, reviewed);
      expect(methods, ['GET', 'PUT']);
    },
  );

  for (final removed in [false, true]) {
    test(
      'edit refuses stale conflicting or removed items (removed: $removed)',
      () async {
        final api = _api((request) async {
          expect(request.method, 'GET');
          return http.Response(
            jsonEncode(
              removed
                  ? []
                  : [
                      {..._saved, 'personalNote': 'Changed on web'},
                    ],
            ),
            200,
          );
        });
        await expectLater(
          api.edit(
            NotebookEntry.fromJson(_saved),
            word: 'All aboard',
            clue: 'A call to passengers',
            note: 'Changed on mobile',
          ),
          throwsA(isA<NotebookEditConflict>()),
        );
      },
    );
  }

  test(
    'ambiguous review and removal reconcile before returning success',
    () async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final methods = <String>[];
      var removed = false;
      final api = _api((request) async {
        methods.add(request.method);
        if (request.method == 'POST') return http.Response('', 503);
        if (request.method == 'DELETE') {
          removed = true;
          return http.Response('', 503);
        }
        return http.Response(
          jsonEncode(
            removed
                ? []
                : [
                    {..._saved, 'reviewedAt': now},
                  ],
          ),
          200,
        );
      });
      expect((await api.review('web-entry')).reviewedAt, now);
      await api.remove('web-entry');
      expect(methods, ['POST', 'GET', 'DELETE', 'GET']);
    },
  );

  test('review response for another entry is rejected', () async {
    final api = _api(
      (_) async => http.Response(
        jsonEncode({..._saved, 'id': 'other', 'reviewedAt': 2}),
        200,
      ),
    );
    await expectLater(api.review('web-entry'), throwsFormatException);
  });

  testWidgets(
    'notebook editor bounds UTF-16, preserves multiline and waits for IME',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final methods = <String>[];
      final api = _api((request) async {
        methods.add(request.method);
        if (request.method == 'GET') {
          return http.Response(jsonEncode([_saved]), 200);
        }
        final body =
            jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>;
        expect(body['word'], '你好');
        expect(body['clue'], 'First line\nSecond line');
        expect((body['personalNote'] as String).length, 500);
        return http.Response.bytes(
          utf8.encode(jsonEncode({...body, 'id': 'web-entry'})),
          200,
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotebookScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SadaContextMenu).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit saved item'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      final word = fields.at(0), clue = fields.at(1), note = fields.at(2);
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.enterText(note, '\u2800');
      await tester.pumpAndSettle();
      expect(
        find.text('Enter visible text or leave this blank.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(note, '😀' * 251);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(note).controller!.text.length, 500);
      expect(find.text('500/500'), findsOneWidget);
      await tester.enterText(clue, 'First line\nSecond line');
      await tester.showKeyboard(word);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '你好',
          selection: TextSelection.collapsed(offset: 2),
          composing: TextRange(start: 0, end: 2),
        ),
      );
      await tester.pump();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(methods, ['GET']);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '你好',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(methods, ['GET', 'GET', 'PUT']);
      expect(find.text('Edit saved item'), findsNothing);
    },
  );

  testWidgets(
    'a refreshed notebook retains filters, and revoked access hides private words',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var fakeNow = DateTime(2027, 1, 2, 12);
      SadaResumeGate.clock = () => fakeNow;
      addTearDown(() => SadaResumeGate.clock = DateTime.now);
      var version = 0;
      var reads = 0;
      final api = _api((request) async {
        reads++;
        expectSync(request.method, 'GET');
        if (version == 2) return http.Response('', 403);
        return http.Response(
          jsonEncode([
            {..._saved, 'word': version == 0 ? 'All aboard' : 'Departure'},
          ]),
          200,
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotebookScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'English'));
      await tester.pumpAndSettle();
      version = 1;
      // Resume refetch is elapsed-gated (60s); advance past the gate.
      fakeNow = fakeNow.add(const Duration(seconds: 61));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(find.text('Departure'), findsWidgets);
      expect(find.text('All aboard'), findsNothing);
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'English'))
            .selected,
        isTrue,
      );
      version = 2;
      fakeNow = fakeNow.add(const Duration(seconds: 61));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(find.text('Departure'), findsNothing);
      expect(find.text('Keep my web note'), findsNothing);
      expect(find.text('Try again'), findsOneWidget);
    },
  );

  testWidgets(
    'late save from a previous reveal cannot mark the new word saved',
    (tester) async {
      final pending = Completer<http.Response>();
      var word = 'All aboard';
      final api = _api((request) async {
        if (request.method == 'GET') return http.Response('[]', 200);
        return pending.future;
      });
      late StateSetter update;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  update = setState;
                  return NotebookSaveWordButton(
                    word: word,
                    clue: 'A clue',
                    languageCode: 'en',
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save word'));
      await tester.pump();
      update(() => word = 'Departure');
      await tester.pumpAndSettle();
      pending.complete(http.Response(jsonEncode(_saved), 200));
      await tester.pumpAndSettle();
      expect(find.text('Saved to Notebook'), findsNothing);
      expect(find.text('Save word'), findsOneWidget);
    },
  );

  testWidgets(
    'conflicting edit remains visible until dismissed, then refreshes the notebook',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      var reads = 0;
      final api = _api((request) async {
        expectSync(request.method, 'GET');
        reads++;
        return http.Response(
          jsonEncode([
            {
              ..._saved,
              'personalNote': reads == 1
                  ? 'Keep my web note'
                  : 'Updated on the web',
            },
          ]),
          200,
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotebookScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SadaContextMenu).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit saved item'));
      await tester.pumpAndSettle();
      final note = find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.byType(TextField),
          )
          .last;
      await tester.enterText(note, 'My unsaved draft');
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, 'Save');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This item changed elsewhere. Close the editor to see the latest version.',
        ),
        findsOneWidget,
      );
      expect(find.text('My unsaved draft'), findsOneWidget);
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      expect(reads, 3);
      expect(find.textContaining('Updated on the web'), findsOneWidget);
      expect(find.text('My unsaved draft'), findsNothing);
    },
  );

  testWidgets(
    'review and remove use server acknowledgement before changing the notebook',
    (tester) async {
      final calls = <String>[];
      final api = _api((request) async {
        calls.add('${request.method} ${request.url.path}');
        return switch (request.method) {
          'GET' => http.Response(jsonEncode([_saved]), 200),
          'POST' => http.Response(
            jsonEncode({
              ..._saved,
              'reviewedAt': DateTime.now().millisecondsSinceEpoch,
            }),
            200,
          ),
          'DELETE' => http.Response('', 204),
          _ => http.Response('', 400),
        };
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotebookScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My saved words'), findsOneWidget);
      await tester.tap(find.text('Show saved context'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mark reviewed'));
      await tester.pumpAndSettle();
      expect(find.text('You’re all caught up for today.'), findsOneWidget);

      await tester.tap(find.byType(SadaContextMenu).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(calls, [
        'GET /api/v1/users/me/notebook',
        'POST /api/v1/users/me/notebook/web-entry/review',
        'DELETE /api/v1/users/me/notebook/web-entry',
      ]);
    },
  );
  testWidgets(
    'notebook source and language filters combine without new HTTP calls',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final calls = <String>[];
      final api = _api((request) async {
        calls.add(request.method);
        return http.Response(
          jsonEncode([
            {..._saved, 'reviewedAt': DateTime.now().millisecondsSinceEpoch},
            {
              ..._saved,
              'id': 'other',
              'word': 'Bonjour',
              'clue': 'French greeting',
              'languageCode': 'fr',
              'categoryLabel': 'Conversation',
              'reviewedAt': DateTime.now().millisecondsSinceEpoch,
            },
          ]),
          200,
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotebookScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2 saved items'), findsOneWidget);
      expect(find.text('All aboard'), findsOneWidget);
      expect(find.text('Bonjour'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Conversation'));
      await tester.pumpAndSettle();
      expect(find.text('All aboard'), findsNothing);
      expect(find.text('Bonjour'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'English'));
      await tester.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'passengers');
      await tester.pumpAndSettle();
      expect(find.text('All aboard'), findsOneWidget);
      expect(find.text('Bonjour'), findsNothing);
      expect(calls, ['GET']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'account change removes the previous account’s editor and private notes',
    (tester) async {
      final calls = <String>[];
      final first = _api((request) async {
        calls.add(request.method);
        return http.Response(jsonEncode([_saved]), 200);
      });
      final second = _api((request) async {
        calls.add(request.method);
        return http.Response('[]', 200);
      });
      final session = _Session();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            notebookApiProvider.overrideWith((ref) {
              return ref.watch(sessionProvider).value == 'account-a'
                  ? first
                  : second;
            }),
            sessionProvider.overrideWith(() => session),
          ],
          child: MaterialApp(
            theme: SadaTheme.dark,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const NotebookScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SadaContextMenu).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit saved item'));
      await tester.pumpAndSettle();
      expect(find.text('Keep my web note'), findsWidgets);
      session.changeAccount();
      await tester.pumpAndSettle();
      expect(find.text('Keep my web note'), findsNothing);
      expect(find.text('Edit saved item'), findsNothing);
      expect(find.text('Nothing saved yet'), findsOneWidget);
      expect(calls, ['GET', 'GET']);
    },
  );
}
