import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/models/profile_edit_values.dart';
import 'package:sadafm_mobile/features/profile/models/profile_creation.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';

Map<String, Object?> _profile(String id, {String? avatar}) => {
  'id': id,
  'username': id,
  'displayName': id,
  'nativeLanguage': 'fr',
  'learningLanguages': [],
  'avatarUrl': avatar,
  'createdAt': '2026-12-11T00:00:00Z',
  'socialStats': {'followingCount': 2, 'followerCount': 3},
};

Map<String, Object?> _matrix(
  String id, {
  List<Map<String, String>> learning = const [],
  List<String> native = const ['fr'],
}) => {'userId': id, 'nativeLanguages': native, 'learningLanguages': learning};

http.Response _json(Map<String, Object?> data) =>
    http.Response(jsonEncode(data), 200);

ApiClient _api(MockClient client) => ApiClient(
  origin: Uri.https('service.test'),
  accessToken: () async => 'token',
  client: client,
);

void main() {
  for (final operation in ['edit', 'delete', 'avatar', 'add', 'remove']) {
    for (final failed in [false, true]) {
      test(
        'late $operation (${failed ? 'failure' : 'success'}) is account scoped',
        () async {
          final pending = Completer<http.Response>();
          final started = Completer<void>();
          var firstReads = 0;
          final first = MockClient((request) async {
            if (request.method == 'GET') {
              firstReads++;
              if (request.url.path.endsWith('/languages')) {
                return _json(
                  _matrix(
                    'account-a',
                    learning: operation == 'remove'
                        ? [
                            {
                              'languageCode': 'en',
                              'proficiencyLevel': 'BEGINNER',
                            },
                          ]
                        : [],
                  ),
                );
              }
              return _json(_profile('account-a'));
            }
            started.complete();
            return pending.future;
          });
          addTearDown(first.close);
          var secondReads = 0;
          final second = MockClient((request) async {
            expect(request.method, 'GET');
            expect(request.url.path, '/api/v1/users/me');
            secondReads++;
            return _json(_profile('account-b'));
          });
          addTearDown(second.close);
          final container = ProviderContainer(
            overrides: [userClientProvider.overrideWithValue(_api(first))],
          );
          addTearDown(container.dispose);
          final subscription = container.listen(
            memberProfileProvider,
            (_, _) {},
          );
          addTearDown(subscription.close);
          expect(
            (await container.read(memberProfileProvider.future))?.id,
            'account-a',
          );
          final controller = container.read(memberProfileProvider.notifier);
          final attempt = switch (operation) {
            'edit' => controller.edit('wrong account', 'private bio'),
            'delete' => controller.deleteAccount(),
            'avatar' => controller.uploadAvatar([1, 2, 3], 'image/jpeg'),
            'add' => controller.addLearning('en'),
            _ => controller.removeLearning('en', expectedLevel: 'BEGINNER'),
          };
          final rejected = expectLater(attempt, throwsA(isA<StateError>()));
          await started.future;

          container.updateOverrides([
            userClientProvider.overrideWithValue(_api(second)),
          ]);
          expect(
            (await container.read(memberProfileProvider.future))?.id,
            'account-b',
          );
          pending.complete(
            failed
                ? http.Response('', 503)
                : _json(_profile('account-a', avatar: 'new-photo')),
          );
          await rejected;
          expect(
            container.read(memberProfileProvider).requireValue?.id,
            'account-b',
          );
          expect(
            firstReads,
            ['edit', 'add', 'remove'].contains(operation) ? 2 : 1,
            reason: 'Do not reconcile an old account after switching',
          );
          expect(
            secondReads,
            1,
            reason: 'Do not read the new account to confirm an old write',
          );
        },
      );
    }
  }

  test('missing profile cannot confirm a failed avatar upload', () async {
    var reads = 0;
    final client = MockClient((request) async {
      if (request.method == 'PUT') return http.Response('', 503);
      if (++reads == 1) {
        return _json(_profile('account-a', avatar: 'old-avatar'));
      }
      return http.Response(
        '{"type":"urn:SadaFM:user:problem:user-not-found"}',
        404,
      );
    });
    addTearDown(client.close);
    final container = ProviderContainer(
      overrides: [userClientProvider.overrideWithValue(_api(client))],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(memberProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    await container.read(memberProfileProvider.future);
    await expectLater(
      container.read(memberProfileProvider.notifier).uploadAvatar([
        1,
        2,
        3,
      ], 'image/jpeg'),
      throwsA(isA<ApiFailure>()),
    );
    expect(
      container.read(memberProfileProvider).requireValue?.avatarUrl,
      'old-avatar',
    );
  });

  test('profile patch preserves another devices unrelated edits, even with a lost response', () async {
    final data = {
      ..._profile('account-a'),
      'bio': 'Old bio',
      'interests': ['MUSIC'],
    };
    final writes = <Map<String, dynamic>>[];
    final transport = MockClient((request) async {
      if (request.method == 'PATCH') {
        final patch = jsonDecode(request.body) as Map<String, dynamic>;
        writes.add(patch);
        data.addAll(patch);
        return http.Response('', 503);
      }
      return http.Response(jsonEncode(data), 200);
    });
    addTearDown(transport.close);
    final container = ProviderContainer(
      overrides: [userClientProvider.overrideWithValue(_api(transport))],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(memberProfileProvider, (_, _) {});
    addTearDown(subscription.close);
    final profile = (await container.read(memberProfileProvider.future))!;
    final base = ProfileEditValues.fromMember(profile);
    data['bio'] = 'Remote bio';
    data['interests'] = ['TRAVEL'];
    await container
        .read(memberProfileProvider.notifier)
        .edit('New name', 'Old bio', baseline: base);
    expect(writes, [
      {'displayName': 'New name'},
    ]);
    final saved = container.read(memberProfileProvider).requireValue!;
    expect(saved.name, 'New name');
    expect(saved.bio, 'Remote bio');
    expect(saved.details.interests, ['TRAVEL']);
  });

  test(
    'profile creation does not publish another identity from avatar response',
    () async {
      var created = false;
      final transport = MockClient((request) async {
        if (request.method == 'POST') {
          created = true;
          return _json(_profile('account-a', avatar: 'original-avatar'));
        }
        if (request.method == 'PUT') {
          return _json(_profile('account-b', avatar: 'wrong-identity'));
        }
        return created
            ? _json(_profile('account-a', avatar: 'original-avatar'))
            : http.Response(
                jsonEncode({'type': 'urn:SadaFM:user:problem:user-not-found'}),
                404,
              );
      });
      addTearDown(transport.close);
      final container = ProviderContainer(
        overrides: [userClientProvider.overrideWithValue(_api(transport))],
      );
      addTearDown(container.dispose);
      final subscription = container.listen(memberProfileProvider, (_, _) {});
      addTearDown(subscription.close);
      expect(await container.read(memberProfileProvider.future), isNull);
      final saved = await container
          .read(memberProfileProvider.notifier)
          .create(
            const ProfileCreation(
              name: 'User',
              nativeLanguage: 'fr',
              gender: 'FEMALE',
            ),
            avatar: (bytes: [1, 2], contentType: 'image/jpeg'),
          );
      expect(saved, isFalse);
      expect(
        container.read(memberProfileProvider).requireValue?.id,
        'account-a',
      );
      expect(
        container.read(memberProfileProvider).requireValue?.avatarUrl,
        'original-avatar',
      );
    },
  );

  test('profile summaries cannot inherit another account’s details', () {
    final first = MemberProfile.fromJson(_profile('account-a'));
    final second = MemberProfile.fromJson({
      'id': 'account-b',
      'username': 'account-b',
      'displayName': 'account-b',
      'nativeLanguage': 'en',
      'learningLanguages': [],
    });
    final result = second.withPreservedSummaryFrom(first);
    expect(result.id, 'account-b');
    expect(result.socialStats, isNull);
    expect(result.createdAt, isNull);
  });
}
