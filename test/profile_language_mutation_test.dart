import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/profile_languages.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/language_matrix_section.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

Map<String, String> _entry(String code, [String level = 'BEGINNER']) => {
  'languageCode': code,
  'proficiencyLevel': level,
};

class _Server {
  List<Map<String, String>> learning = [];
  List<String> native = ['ar'];
  final requests = <String>[];
  bool loseResponse = false;
  bool conditional = false;
  bool conflict = false;
  final writes = <Map<String, dynamic>>[];
  final deleteQueries = <Map<String, String>>[];
  bool wrongIdentity = false;
  bool failReadAfterWrite = false;
  late final MockClient client = MockClient((request) async {
    final path = request.url.path;
    requests.add('${request.method} $path');
    if (request.method == 'GET') {
      if (failReadAfterWrite && requests.any((r) => r.startsWith('POST'))) {
        return http.Response('', 503);
      }
      if (path.endsWith('/me')) {
        return _json({
          'id': 'member',
          'username': 'salma',
          'displayName': 'Salma',
          'nativeLanguage': 'ar',
          'nativeLanguages': native,
          'learningLanguages': learning,
          if (conditional) 'profileRevision': 'a' * 64,
        });
      }
      expect(path, '/api/v1/users/me/languages');
      return matrix();
    }
    if (request.method == 'POST') {
      final data = jsonDecode(request.body) as Map<String, dynamic>;
      writes.add(data);
      if (conflict) {
        native = [...native, data['languageCode'] as String];
        learning = learning
            .where((entry) => entry['languageCode'] != data['languageCode'])
            .toList();
        return http.Response(
          '{"type":"urn:SadaFM:user:problem:language-changed"}',
          409,
        );
      }
      learning = [
        ...learning.where(
          (entry) => entry['languageCode'] != data['languageCode'],
        ),
        _entry(
          data['languageCode'] as String,
          data['proficiencyLevel'] as String,
        ),
      ];
    } else if (request.method == 'DELETE') {
      deleteQueries.add(request.url.queryParameters);
      learning = learning
          .where((e) => e['languageCode'] != path.split('/').last)
          .toList();
    }
    if (loseResponse) throw http.ClientException('response lost');
    return matrix(id: wrongIdentity ? 'other-account' : 'member');
  });

  http.Response matrix({String id = 'member'}) => _json({
    'userId': id,
    'nativeLanguages': native,
    'learningLanguages': learning,
  });

  ApiClient get api => ApiClient(
    origin: Uri.https('users.test'),
    accessToken: () async => 'token',
    client: client,
  );
}

http.Response _json(Map<String, Object?> value) =>
    http.Response(jsonEncode(value), 200);

Future<ProviderContainer> _container(_Server server) async {
  final container = ProviderContainer(
    overrides: [userClientProvider.overrideWithValue(server.api)],
  );
  addTearDown(server.client.close);
  addTearDown(container.dispose);
  final profile = container.listen(memberProfileProvider, (_, _) {});
  final languages = container.listen(profileLanguagesProvider('me'), (_, _) {});
  addTearDown(profile.close);
  addTearDown(languages.close);
  await container.read(profileLanguagesProvider('me').future);
  return container;
}

void main() {
  test(
    'server capability enables role and level conditions for language writes',
    () async {
      final server = _Server()..conditional = true;
      final container = await _container(server);
      final controller = container.read(memberProfileProvider.notifier);
      await controller.addLearning('fr');
      expect(server.writes.single['expectedRole'], 'ABSENT');
      expect(server.writes.single.containsKey('expectedLevel'), isFalse);
      await controller.addLearning(
        'fr',
        proficiencyLevel: 'ADVANCED',
        expectedLevel: 'BEGINNER',
      );
      expect(server.writes.last['expectedRole'], 'LEARNING');
      expect(server.writes.last['expectedLevel'], 'BEGINNER');
      await controller.removeLearning('fr', expectedLevel: 'ADVANCED');
      expect(server.deleteQueries.single, {
        'expectedRole': 'LEARNING',
        'expectedLevel': 'ADVANCED',
      });
    },
  );

  test(
    'conditional conflict refreshes actual language role without retrying',
    () async {
      final server = _Server()
        ..conditional = true
        ..conflict = true;
      final container = await _container(server);
      final controller = container.read(memberProfileProvider.notifier);
      await expectLater(
        controller.addLearning('fr'),
        throwsA(isA<LanguageChangeConflict>()),
      );
      expect(server.writes.length, 1);
      expect(
        container.read(memberProfileProvider).requireValue?.nativeLanguages,
        contains('fr'),
      );
    },
  );

  test(
    'successful language matrix is authoritative without a second read',
    () async {
      final server = _Server()..failReadAfterWrite = true;
      final container = await _container(server);
      expect(server.requests, ['GET /api/v1/users/me']);
      await container.read(memberProfileProvider.notifier).addLearning('en');
      expect(server.requests, [
        'GET /api/v1/users/me',
        'GET /api/v1/users/me/languages',
        'POST /api/v1/users/me/languages',
      ]);
      expect(container.read(memberProfileProvider).requireValue!.learning, [
        'en',
      ]);
      expect(
        (await container.read(profileLanguagesProvider('me').future))
            .levelOf('en'),
        'BEGINNER',
      );
    },
  );

  test('two learning languages still support proficiency updates', () async {
    final server = _Server()..learning = [_entry('en'), _entry('fr')];
    final container = await _container(server);
    final controller = container.read(memberProfileProvider.notifier);
    await expectLater(
      controller.addLearning('de'),
      throwsA(isA<LanguageChangeConflict>()),
    );
    expect(server.requests.where((r) => r.startsWith('POST')), isEmpty);
    await controller.addLearning(
      'en',
      proficiencyLevel: 'FLUENT',
      expectedLevel: 'BEGINNER',
    );
    expect(
      (await container.read(profileLanguagesProvider('me').future))
          .levelOf('en'),
      'FLUENT',
    );
    await controller.removeLearning('fr', expectedLevel: 'BEGINNER');
    expect(
      (await container.read(profileLanguagesProvider('me').future))
          .canAddLearning,
      isTrue,
    );
  });

  test(
    'stale actions never convert or delete a secondary native language',
    () async {
      final server = _Server()..learning = [_entry('en')];
      final container = await _container(server);
      server.learning = [];
      server.native = ['ar', 'en'];
      final controller = container.read(memberProfileProvider.notifier);
      await expectLater(
        controller.addLearning(
          'en',
          proficiencyLevel: 'ADVANCED',
          expectedLevel: 'BEGINNER',
        ),
        throwsA(isA<LanguageChangeConflict>()),
      );
      await expectLater(
        controller.removeLearning('en', expectedLevel: 'BEGINNER'),
        throwsA(isA<LanguageChangeConflict>()),
      );
      expect(server.requests.where((r) => !r.startsWith('GET')), isEmpty);
      expect(
        (await container.read(profileLanguagesProvider('me').future))
            .nativeLanguages,
        ['ar', 'en'],
      );
    },
  );

  test(
    'a stale level selection cannot overwrite another device’s level',
    () async {
      final server = _Server()..learning = [_entry('en')];
      final container = await _container(server);
      server.learning = [_entry('en', 'ADVANCED')];
      await expectLater(
        container
            .read(memberProfileProvider.notifier)
            .addLearning(
              'en',
              proficiencyLevel: 'FLUENT',
              expectedLevel: 'BEGINNER',
            ),
        throwsA(isA<LanguageChangeConflict>()),
      );
      expect(server.requests.where((r) => r.startsWith('POST')), isEmpty);
      expect(
        (await container.read(profileLanguagesProvider('me').future))
            .levelOf('en'),
        'ADVANCED',
      );
    },
  );

  test(
    'lost add/remove responses reconcile without duplicate writes',
    () async {
      final server = _Server()..loseResponse = true;
      final container = await _container(server);
      final controller = container.read(memberProfileProvider.notifier);
      await controller.addLearning('en');
      expect(
        (await container.read(profileLanguagesProvider('me').future))
            .levelOf('en'),
        'BEGINNER',
      );
      await controller.removeLearning('en', expectedLevel: 'BEGINNER');
      expect(
        (await container.read(profileLanguagesProvider('me').future))
            .learningLanguages,
        isEmpty,
      );
      expect(server.requests.where((r) => !r.startsWith('GET')), [
        'POST /api/v1/users/me/languages',
        'DELETE /api/v1/users/me/languages/en',
      ]);
    },
  );

  test(
    'wrong identity response cannot be published when verification fails',
    () async {
      final server = _Server()
        ..wrongIdentity = true
        ..failReadAfterWrite = true;
      final container = await _container(server);
      await expectLater(
        container.read(memberProfileProvider.notifier).addLearning('en'),
        throwsA(isA<FormatException>()),
      );
      expect(
        container.read(memberProfileProvider).requireValue!.learning,
        isEmpty,
      );
    },
  );

  testWidgets('the full language list hides add but keeps level management', (
    tester,
  ) async {
    final server = _Server()
      ..learning = [_entry('en', 'ADVANCED'), _entry('fr', 'BEGINNER')];
    addTearDown(server.client.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [userClientProvider.overrideWithValue(server.api)],
        child: MaterialApp(
          theme: SadaTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(
            body: SafeArea(
              child: LanguageMatrixSection(userId: 'me', editable: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('English'), findsOneWidget);
    expect(find.text('Advanced'), findsOneWidget);
    expect(find.text('French'), findsOneWidget);
    expect(find.text('Add language'), findsNothing);
    expect(find.byTooltip('Manage learning language'), findsNWidgets(2));
    expect(server.requests, ['GET /api/v1/users/me']);
  });
}
