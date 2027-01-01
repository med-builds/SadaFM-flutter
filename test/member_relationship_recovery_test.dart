import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/connections/data/connections_api.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';

void main() {
  MemberRelationshipActions actions(
    Future<http.Response> Function(http.Request) handle,
    List<String> refreshed, {
    bool conditional = false,
  }) => MemberRelationshipActions(
    ConnectionsApi(
      ApiClient(
        origin: Uri.https('users.test'),
        client: MockClient(handle),
        accessToken: () async => 'token',
      ),
    ),
    refreshed.add,
    () => conditional,
  );

  for (final blocked in [true, false]) {
    test(
      'conditional block recovery reads exact caller status (blocked: $blocked)',
      () async {
        final methods = <String>[], refreshed = <String>[];
        final api = actions(
          (request) async {
            methods.add(request.method);
            expect(request.url.path, '/api/v1/users/member/block');
            if (request.method != 'GET') return http.Response('', 503);
            return http.Response(jsonEncode({'blockedByMe': blocked}), 200);
          },
          refreshed,
          conditional: true,
        );
        await api.setBlocked('member', blocked);
        expect(methods, [blocked ? 'POST' : 'DELETE', 'GET']);
        expect(refreshed, ['member']);
      },
    );
  }

  for (final intent in [true, false]) {
    test(
      'ambiguous follow uses a confirmed read, not a duplicate mutation ($intent)',
      () async {
        final calls = <String>[], refreshed = <String>[];
        final api = actions((request) async {
          calls.add(request.method);
          if (request.method != 'GET') return http.Response('', 503);
          expect(request.url.path, '/api/v1/users/member/social');
          return http.Response(jsonEncode({'followedByMe': intent}), 200);
        }, refreshed);
        await api.setFollowing('member', intent);
        expect(calls, [intent ? 'POST' : 'DELETE', 'GET']);
        expect(refreshed, ['member']);
      },
    );
  }

  test('mismatching follow read keeps the original error and refreshes the relationship', () async {
    final refreshed = <String>[];
    final api = actions(
      (request) async => request.method == 'GET'
          ? http.Response('{"followedByMe":false}', 200)
          : http.Response('', 503),
      refreshed,
    );
    await expectLater(
      api.setFollowing('member', true),
      throwsA(isA<ApiFailure>()),
    );
    expect(refreshed, ['member']);
  });

  test('authorization failure does not send a reconciliation call', () async {
    final calls = <String>[], refreshed = <String>[];
    final api = actions((request) async {
      calls.add(request.method);
      return http.Response('', 403);
    }, refreshed);
    await expectLater(
      api.setFollowing('member', true),
      throwsA(isA<ApiFailure>()),
    );
    expect(calls, ['POST']);
    expect(refreshed, isEmpty);
  });

  test(
    'ambiguous block confirms only a positive match from the owner list',
    () async {
      final methods = <String>[], refreshed = <String>[];
      final api = actions((request) async {
        methods.add(request.method);
        if (request.method == 'POST') return http.Response('', 503);
        expect(request.url.path, '/api/v1/users/me/blocks');
        return http.Response('[{"id":"member"}]', 200);
      }, refreshed);
      await api.setBlocked('member', true);
      expect(methods, ['POST', 'GET']);
      expect(refreshed, ['member']);
    },
  );

  test('ambiguous unblock cannot prove absence from capped list', () async {
    final methods = <String>[], refreshed = <String>[];
    final api = actions((request) async {
      methods.add(request.method);
      return http.Response('', 503);
    }, refreshed);
    await expectLater(
      api.setBlocked('member', false),
      throwsA(isA<ApiFailure>()),
    );
    expect(methods, ['DELETE']);
    expect(refreshed, ['member']);
  });
}
