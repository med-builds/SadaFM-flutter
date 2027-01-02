import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/connections/data/connections_api.dart';
import 'package:sadafm_mobile/features/discovery/data/discovery_api.dart';
import 'package:sadafm_mobile/features/settings/data/preferences_api.dart';
import 'package:sadafm_mobile/features/notifications/data/notifications_api.dart';
import 'package:sadafm_mobile/features/profile/data/profile_api.dart';
import 'package:sadafm_mobile/features/profile/models/language_matrix.dart';

void main() {
  ApiClient api(http.Client client) => ApiClient(
    origin: Uri.parse('https://example.test'),
    client: client,
    accessToken: () async => 'test-token',
  );
  test('authenticated routes and paired cursor', () async {
    final client = MockClient((r) async {
      expect(r.url.path, '/api/v1/voice-rooms');
      expect(r.url.queryParameters, {
        'size': '20',
        'afterCreatedAt': 'time',
        'afterId': 'id',
        'expand': 'speakers',
        'targetLanguage': 'ar',
      });
      expect(r.headers['authorization'], 'Bearer test-token');
      expect(r.followRedirects, isFalse);
      return http.Response('[]', 200);
    });
    addTearDown(client.close);
    expect(
      (await DiscoveryApi(
        api(client),
      ).rooms(language: 'ar', afterCreatedAt: 'time', afterId: 'id')).data,
      [],
    );
    expect(
      () => DiscoveryApi(api(client)).rooms(afterId: 'id'),
      throwsArgumentError,
    );
  });
  test('uses fresh DPoP headers for the resolved method and URL', () async {
    Uri? signedUri;
    String? signedMethod;
    var tokenRead = false;
    final client = MockClient((request) async {
      expect(request.method, 'GET');
      expect(request.url.path, '/api/v1/users/me');
      expect(request.headers['authorization'], 'DPoP test-token');
      expect(request.headers['dpop'], 'proof-for-this-request');
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final authenticatedApi = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async {
        tokenRead = true;
        return 'test-token';
      },
      requestHeaders: (uri, method) async {
        signedUri = uri;
        signedMethod = method;
        return {
          'authorization': 'DPoP test-token',
          'DPoP': 'proof-for-this-request',
        };
      },
    );

    await authenticatedApi.request('get', ['users', 'me']);

    expect(signedUri, Uri.parse('https://example.test/api/v1/users/me'));
    expect(signedMethod, 'GET');
    expect(tokenRead, isFalse);
  });
  test('ETag conditional GET handles 304', () async {
    final client = MockClient((r) async {
      expect(r.headers['if-none-match'], '"v1"');
      return http.Response('', 304);
    });
    addTearDown(client.close);
    final response = await PreferencesApi(api(client))
        .preferences(etag: '"v1"');
    expect(response.status, 304);
    expect(response.etag, '"v1"');
    expect(response.data, isNull);
  });
  test(
    'reset preferences uses authenticated DELETE and reads defaults',
    () async {
      final client = MockClient((r) async {
        expect(r.method, 'DELETE');
        expect(r.url.path, '/api/v1/users/me/preferences');
        expect(r.headers['authorization'], 'Bearer test-token');
        expect(r.bodyBytes, isEmpty);
        return http.Response(
          '{"theme":"SYSTEM","uiLanguage":"en","privacy":{"allowRoomInvites":"EVERYONE","showOnlineStatus":true},"notifications":{"hostWentLive":true,"roomDirectInvite":true,"commentMentions":true,"newFollower":true}}',
          200,
          headers: {'etag': '"defaults"'},
        );
      });
      addTearDown(client.close);

      final response = await PreferencesApi(api(client)).reset();

      expect(response.status, 200);
      expect(response.etag, '"defaults"');
      expect((response.data as Map<String, dynamic>)['theme'], 'SYSTEM');
    },
  );
  test('per-follow live alerts read mute state and patch it', () async {
    final requests = <http.Request>[];
    final client = MockClient((r) async {
      requests.add(r);
      if (r.method == 'GET') return http.Response('{"muted":false}', 200);
      return http.Response('', 204);
    });
    addTearDown(client.close);
    final connections = ConnectionsApi(api(client));

    expect(
      ((await connections.liveNotifications('hana')).data
          as Map<String, dynamic>)['muted'],
      isFalse,
    );
    final update = await connections.updateLiveNotifications(
      'hana',
      muted: true,
    );

    expect(requests[0].method, 'GET');
    expect(
      requests[0].url.path,
      '/api/v1/users/hana/follow/live-notifications',
    );
    expect(requests[1].method, 'PATCH');
    expect(requests[1].headers['authorization'], 'Bearer test-token');
    expect(requests[1].body, '{"muted":true}');
    expect(update.status, 204);
  });
  test(
    'avatar uploads raw image bytes to the authenticated user route',
    () async {
      final image = [0xff, 0xd8, 0xff, 0xd9];
      final client = MockClient((r) async {
        expect(r.method, 'PUT');
        expect(r.url.path, '/api/v1/users/me/avatar');
        expect(r.headers['authorization'], 'Bearer test-token');
        expect(r.headers['content-type'], 'image/jpeg');
        expect(r.bodyBytes, image);
        return http.Response('{"avatarUrl":"/api/v1/users/me/avatar/2"}', 200);
      });
      addTearDown(client.close);

      final response = await ProfileApi(api(client))
          .uploadAvatar(image, 'image/jpeg');

      expect(response.status, 200);
      expect(
        (response.data as Map<String, dynamic>)['avatarUrl'],
        isA<String>(),
      );
    },
  );
  test('owner and public language reads parse proficiency levels', () async {
    final paths = <String>[];
    final client = MockClient((r) async {
      paths.add(r.url.path);
      return http.Response(
        '{"userId":"member","nativeLanguages":["en"],"learningLanguages":[{"languageCode":"fr","proficiencyLevel":"FLUENT"}]}',
        200,
      );
    });
    addTearDown(client.close);
    final profile = ProfileApi(api(client));

    final owner = LanguageMatrix.fromJson(
      (await profile.languages()).data as Map<String, dynamic>,
    );
    final public = LanguageMatrix.fromJson(
      (await profile.languages(id: 'member')).data as Map<String, dynamic>,
    );

    expect(paths, [
      '/api/v1/users/me/languages',
      '/api/v1/users/member/languages',
    ]);
    expect(owner.nativeLanguages, ['en']);
    expect(owner.learningLanguages.single.languageCode, 'fr');
    expect(owner.learningLanguages.single.proficiencyLevel, 'FLUENT');
    expect(public.learningLanguages.single.proficiencyLevel, 'FLUENT');
  });
  test(
    'language changes set a server level and delete only a listed code',
    () async {
      final client = MockClient((r) async {
        if (r.method == 'POST') {
          expect(r.url.path, '/api/v1/users/me/languages');
          expect(
            r.body,
            '{"languageCode":"fr","languageType":"LEARNING","proficiencyLevel":"FLUENT"}',
          );
          return http.Response(
            '{"userId":"member","nativeLanguages":["en"],"learningLanguages":[{"languageCode":"fr","proficiencyLevel":"FLUENT"}]}',
            200,
          );
        }
        expect(r.method, 'DELETE');
        expect(r.url.path, '/api/v1/users/me/languages/fr');
        expect(r.bodyBytes, isEmpty);
        return http.Response(
          '{"userId":"member","nativeLanguages":["en"],"learningLanguages":[]}',
          200,
        );
      });
      addTearDown(client.close);
      final profile = ProfileApi(api(client));

      await profile.addLearning('fr', proficiencyLevel: 'FLUENT');
      final removed = LanguageMatrix.fromJson(
        (await profile.removeLearning('fr')).data as Map<String, dynamic>,
      );

      expect(removed.learningLanguages, isEmpty);
      expect(removed.nativeLanguages, ['en']);
    },
  );
  test('owner account deletion sends an authenticated DELETE', () async {
    final client = MockClient((r) async {
      expect(r.method, 'DELETE');
      expect(r.url.path, '/api/v1/users/me');
      expect(r.headers['authorization'], 'Bearer test-token');
      expect(r.bodyBytes, isEmpty);
      return http.Response('', 204);
    });
    addTearDown(client.close);

    final response = await ProfileApi(api(client)).deleteMe();

    expect(response.status, 204);
    expect(response.data, isNull);
  });
  test(
    'username availability and profile edits use the user service contract',
    () async {
      final requests = <http.Request>[];
      final client = MockClient((r) async {
        requests.add(r);
        if (r.method == 'GET') {
          return http.Response(
            '{"username":"salma.languages","available":true}',
            200,
          );
        }
        return http.Response(
          '{"id":"member","username":"salma.languages","displayName":"Salma","nativeLanguage":"fr","learningLanguages":[],"bio":""}',
          200,
        );
      });
      addTearDown(client.close);
      final profile = ProfileApi(api(client));

      expect(await profile.isUsernameAvailable('salma.languages'), isTrue);
      await profile.edit('Salma', '', username: 'salma.languages');

      expect(requests[0].method, 'GET');
      expect(requests[0].url.path, '/api/v1/users/username-available');
      expect(requests[0].url.queryParameters, {'username': 'salma.languages'});
      expect(requests[1].method, 'PATCH');
      expect(requests[1].url.path, '/api/v1/users/me');
      expect(requests[1].headers['authorization'], 'Bearer test-token');
      expect(
        requests[1].body,
        '{"displayName":"Salma","bio":"","username":"salma.languages"}',
      );
    },
  );
  test('no retry or false success for denied mutations', () async {
    var count = 0;
    final client = MockClient((r) async {
      count++;
      expect(r.method, 'DELETE');
      return http.Response('{"detail":"private"}', 403);
    });
    addTearDown(client.close);
    await expectLater(
      NotificationsApi(api(client)).clearNotifications(NotificationFilter.live),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 403)),
    );
    expect(count, 1);
  });
  test('insecure origin rejected', () {
    final client = MockClient((r) async => http.Response('', 200));
    addTearDown(client.close);
    expect(
      () => ApiClient(
        origin: Uri.parse('http://example.test'),
        client: client,
        accessToken: () async => 'token',
      ),
      throwsArgumentError,
    );
  });
  test('local HTTP is restricted to the opted-in loopback proxy', () {
    final client = MockClient((r) async => http.Response('', 200));
    addTearDown(client.close);

    expect(
      () => ApiClient(
        origin: Uri.parse('http://127.0.0.1:4200'),
        client: client,
        accessToken: () async => 'token',
      ),
      throwsArgumentError,
    );
    expect(
      () => ApiClient(
        origin: Uri.parse('http://127.0.0.1:8081'),
        client: client,
        accessToken: () async => 'token',
        allowLocalDevelopmentHttp: true,
      ),
      throwsArgumentError,
    );
    expect(
      ApiClient(
        origin: Uri.parse('http://127.0.0.1:4200'),
        client: client,
        accessToken: () async => 'token',
        allowLocalDevelopmentHttp: true,
      ),
      isA<ApiClient>(),
    );
  });
  test('GET retries transient gateway failure with fresh DPoP proof', () async {
    var calls = 0;
    final proofs = <String?>[];
    final client = MockClient((r) async {
      calls++;
      proofs.add(r.headers['dpop']);
      if (calls < 3) return http.Response('{}', 502);
      return http.Response('{"content":[]}', 200);
    });
    addTearDown(client.close);
    final delays = <Duration>[];
    final retrying = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      requestHeaders: (uri, method) async => {
        'authorization': 'DPoP test-token',
        'DPoP': 'proof-$calls',
      },
      retrySleeper: (delay) async => delays.add(delay),
    );
    final response = await DiscoveryApi(retrying).rooms();
    expect(response.status, 200);
    expect(calls, 3);
    expect(proofs.toSet(), hasLength(3));
    // Equal-jitter backoff: half fixed, half random.
    expect(delays, hasLength(2));
    expect(delays[0], greaterThanOrEqualTo(const Duration(milliseconds: 500)));
    expect(delays[0], lessThanOrEqualTo(const Duration(seconds: 1)));
    expect(delays[1], greaterThanOrEqualTo(const Duration(seconds: 1)));
    expect(delays[1], lessThanOrEqualTo(const Duration(seconds: 2)));
  });
  test('GETs retry by default, opt out per request, POSTs opt in', () async {
    var calls = 0;
    final statuses = [503, 200, 503, 503, 503, 200];
    final client = MockClient((r) async {
      return http.Response('{}', statuses[calls++]);
    });
    addTearDown(client.close);
    final retrying = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      retrySleeper: (_) async {},
    );
    // Default: GET retries without any flag.
    expect((await retrying.request('GET', ['users', 'me'])).status, 200);
    expect(calls, 2);
    // Opt-out: a GET that must fail fast.
    await expectLater(
      retrying.request('GET', ['users', 'me'], retryTransient: false),
      throwsA(isA<ApiFailure>()),
    );
    expect(calls, 3);
    // Default: POST (mutation) never retries.
    await expectLater(
      retrying.request('POST', ['voice-rooms'], body: {}),
      throwsA(isA<ApiFailure>()),
    );
    expect(calls, 4);
    // Opt-in: read-only batch POST retries like a GET.
    expect(
      (await retrying.request(
        'POST',
        ['users', 'batch'],
        body: {
          'ids': ['a'],
        },
        retryTransient: true,
      )).status,
      200,
    );
    expect(calls, 6);
  });

  test('401 renews credentials once and retries with a fresh proof', () async {
    var calls = 0;
    var renewals = 0;
    var unauthorized = 0;
    final proofs = <String?>[];
    final client = MockClient((r) async {
      calls++;
      proofs.add(r.headers['dpop']);
      return http.Response('{}', calls == 1 ? 401 : 200);
    });
    addTearDown(client.close);
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      requestHeaders: (uri, method) async => {
        'authorization': 'DPoP test-token',
        'DPoP': 'proof-$calls',
      },
      renewCredentials: () async => renewals++,
      onUnauthorized: () => unauthorized++,
      retrySleeper: (_) async {},
    );
    expect((await api.request('GET', ['users', 'me'])).status, 200);
    expect(calls, 2);
    expect(renewals, 1);
    expect(unauthorized, 0);
    expect(proofs.toSet(), hasLength(2));
  });

  test('second 401 after renewal notifies unauthorized and rethrows', () async {
    var calls = 0;
    var renewals = 0;
    var unauthorized = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('{}', 401);
    });
    addTearDown(client.close);
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      renewCredentials: () async => renewals++,
      onUnauthorized: () => unauthorized++,
      retrySleeper: (_) async {},
    );
    await expectLater(
      api.request('POST', ['voice-rooms'], body: {}),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
    );
    expect(calls, 2);
    expect(renewals, 1);
    expect(unauthorized, 1);
  });

  test('failed renewal notifies unauthorized without a retry', () async {
    var calls = 0;
    var unauthorized = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('{}', 401);
    });
    addTearDown(client.close);
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      renewCredentials: () async => throw StateError('refresh rejected'),
      onUnauthorized: () => unauthorized++,
      retrySleeper: (_) async {},
    );
    await expectLater(
      api.request('GET', ['users', 'me']),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 401)),
    );
    expect(calls, 1);
    expect(unauthorized, 1);
  });

  test('concurrent 401s share one credential renewal', () async {
    var calls = 0;
    var renewals = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('{}', calls <= 2 ? 401 : 200);
    });
    addTearDown(client.close);
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      renewCredentials: () async {
        renewals++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      },
      retrySleeper: (_) async {},
    );
    final responses = await Future.wait([
      api.request('GET', ['users', 'me']),
      api.request('GET', ['voice-rooms']),
    ]);
    expect(responses.map((r) => r.status), [200, 200]);
    expect(renewals, 1);
  });

  test('Retry-After floors the retry delay', () async {
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      return calls == 1
          ? http.Response('{}', 429, headers: {'retry-after': '3'})
          : http.Response('{}', 200);
    });
    addTearDown(client.close);
    final delays = <Duration>[];
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      retrySleeper: (delay) async => delays.add(delay),
    );
    expect((await api.request('GET', ['users', 'me'])).status, 200);
    expect(delays, [const Duration(seconds: 3)]);
  });

  test(
    'elapsed budget stops scheduling retries past ~25s by default',
    () async {
      var calls = 0;
      final client = MockClient((r) async {
        calls++;
        return http.Response('{}', 429, headers: {'retry-after': '60'});
      });
      addTearDown(client.close);
      final delays = <Duration>[];
      final api = ApiClient(
        origin: Uri.parse('https://example.test'),
        client: client,
        accessToken: () async => 'test-token',
        retrySleeper: (delay) async => delays.add(delay),
      );
      // Retry-After (capped at 30s) would end past the 25s budget: surface
      // the 429 instead of sleeping through it.
      await expectLater(
        api.request('GET', ['users', 'me']),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 429)),
      );
      expect(calls, 1);
      expect(delays, isEmpty);
    },
  );

  test('configurable budget bounds total retry elapsed time', () async {
    var calls = 0;
    final client = MockClient((r) async {
      calls++;
      return http.Response('{}', 503, headers: {'retry-after': '2'});
    });
    addTearDown(client.close);
    var now = DateTime.utc(2027);
    final delays = <Duration>[];
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: client,
      accessToken: () async => 'test-token',
      retryClock: () => now,
      retrySleeper: (delay) async {
        delays.add(delay);
        now = now.add(delay);
      },
    );
    await expectLater(
      api.request('GET', [
        'users',
        'me',
      ], retryBudget: const Duration(seconds: 3)),
      throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 503)),
    );
    // First 2s wait fits the 3s budget; the second would end at 4s.
    expect(calls, 2);
    expect(delays, [const Duration(seconds: 2)]);
  });

  test('parseRetryAfter handles seconds, HTTP-date, and garbage', () {
    expect(parseRetryAfter('5'), const Duration(seconds: 5));
    expect(parseRetryAfter('0'), isNull);
    expect(parseRetryAfter('-3'), isNull);
    expect(parseRetryAfter('soon'), isNull);
    expect(parseRetryAfter(null), isNull);
    final now = DateTime.utc(2027, 1, 1, 12);
    expect(
      parseRetryAfter('Fri, 01 Jan 2027 12:00:30 GMT', now: now),
      const Duration(seconds: 30),
    );
    expect(parseRetryAfter('Fri, 01 Jan 2027 11:59:00 GMT', now: now), isNull);
  });
}
