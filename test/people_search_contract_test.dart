import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/people/data/people_api.dart';

void main() {
  test(
    'all directory requests enforce backend size and paired cursor contracts',
    () async {
      final requests = <http.Request>[];
      final transport = MockClient((request) async {
        requests.add(request);
        return http.Response('[]', 200);
      });
      addTearDown(transport.close);
      final api = PeopleApi(
        ApiClient(
          origin: Uri.https('users.test'),
          client: transport,
          accessToken: () async => 'token',
        ),
      );
      expect(() => api.search('😀' * 26), throwsArgumentError);
      expect(() => api.explore(query: '😀' * 26), throwsArgumentError);
      expect(() => api.explore(afterId: 'member'), throwsArgumentError);
      expect(
        () => api.matches(afterTime: '2026-12-01T00:00:00Z'),
        throwsArgumentError,
      );
      expect(requests, isEmpty);
      await api.search('😀' * 25);
      await api.explore(
        query: '😀' * 25,
        afterId: 'member',
        afterTime: '2026-12-01T00:00:00Z',
      );
      expect(requests.map((r) => r.url.queryParameters['q']), [
        '😀' * 25,
        '😀' * 25,
      ]);
    },
  );
}
