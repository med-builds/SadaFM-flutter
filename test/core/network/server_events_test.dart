import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/core/network/server_events.dart';

class _StreamingClient extends http.BaseClient {
  _StreamingClient(this.response);
  final http.StreamedResponse response;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      response;
}

void main() {
  test('SSE retries only transient failures with bounded backoff', () {
    for (final status in [408, 429, 500, 502, 503, 504]) {
      expect(
        transientReadRetryDelay(0, ApiFailure(status)),
        Duration(seconds: 1),
      );
      expect(
        transientReadRetryDelay(3, ApiFailure(status)),
        Duration(seconds: 8),
      );
      expect(transientReadRetryDelay(4, ApiFailure(status)), isNull);
    }
    for (final status in [400, 401, 403, 404, 409, 422, 501]) {
      expect(transientReadRetryDelay(0, ApiFailure(status)), isNull);
    }
    expect(
      transientReadRetryDelay(0, http.ClientException('Offline')),
      Duration(seconds: 1),
    );
    expect(
      transientReadRetryDelay(0, TimeoutException('Offline')),
      Duration(seconds: 1),
    );
    expect(
      transientReadRetryDelay(0, const FormatException('Invalid response')),
      isNull,
    );
    expect(transientReadRetryDelay(0, StateError('Invalid state')), isNull);
  });

  for (final (status, contentType) in [
    (503, 'text/html'),
    (200, 'text/html'),
  ]) {
    test('SSE closes a rejected response body ($status)', () async {
      var cancelled = false;
      final body = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      addTearDown(body.close);
      final transport = _StreamingClient(
        http.StreamedResponse(
          body.stream,
          status,
          headers: {'content-type': contentType},
        ),
      );
      addTearDown(transport.close);
      final api = ApiClient(
        origin: Uri.parse('https://example.test'),
        client: transport,
        accessToken: () async => 'test-token',
      );
      await expectLater(
        openEvents(api, transport, ['notifications', 'stream']).toList(),
        status != 200
            ? throwsA(
                isA<ApiFailure>().having((e) => e.status, 'status', status),
              )
            : throwsFormatException,
      );
      expect(cancelled, isTrue);
    });
  }

  test(
    'SSE handles split UTF-8, BOM, CRLF, inherited id and empty event names',
    () async {
      final bytes = utf8.encode(
        '\ufeffid: 7\r\nevent:\r\ndata: مرحبا\r\ndata: world\r\n\r\ndata: next\n\ndata: truncated',
      );
      final events = await decodeEvents(
        Stream.fromIterable(bytes.map((b) => [b])),
      ).toList();
      expect(events.map((e) => (e.name, e.data, e.id)), [
        ('message', 'مرحبا\nworld', '7'),
        ('message', 'next', '7'),
      ]);
    },
  );

  test('SSE rejects an unbounded incomplete line', () async {
    await expectLater(
      decodeEvents(Stream.value(List.filled(256 * 1024 + 1, 65))).toList(),
      throwsFormatException,
    );
  });

  test('SSE rejects an oversized multiline event', () async {
    final line = utf8.encode('data: ${'x' * (220 * 1024)}\n');
    await expectLater(
      decodeEvents(Stream.fromIterable(List.filled(5, line))).toList(),
      throwsFormatException,
    );
  });

  test('SSE rejects malformed UTF-8 before dispatch', () async {
    await expectLater(
      decodeEvents(Stream.value([255, 10, 10])).toList(),
      throwsFormatException,
    );
  });

  test(
    'SSE requests use DPoP headers for the event URL and GET method',
    () async {
      Uri? signedUri;
      String? signedMethod;
      final transport = MockClient((request) async {
        expect(request.method, 'GET');
        expect(request.url.path, '/api/v1/notifications/stream');
        expect(request.headers['authorization'], 'DPoP test-token');
        expect(request.headers['dpop'], 'event-proof');
        expect(request.headers['last-event-id'], 'event-7');
        return http.Response(
          '',
          200,
          headers: {'content-type': 'text/event-stream'},
        );
      });
      addTearDown(transport.close);
      final api = ApiClient(
        origin: Uri.parse('https://example.test'),
        client: transport,
        accessToken: () async => 'test-token',
        requestHeaders: (uri, method) async {
          signedUri = uri;
          signedMethod = method;
          return {'authorization': 'DPoP test-token', 'DPoP': 'event-proof'};
        },
      );

      await openEvents(api, transport, [
        'notifications',
        'stream',
      ], lastId: 'event-7').toList();

      expect(
        signedUri,
        Uri.parse('https://example.test/api/v1/notifications/stream'),
      );
      expect(signedMethod, 'GET');
    },
  );

  test('SSE requests preserve the selected target language', () async {
    final transport = MockClient((request) async {
      expect(request.url.queryParameters, {'targetLanguage': 'fr'});
      return http.Response(
        '',
        200,
        headers: {'content-type': 'text/event-stream'},
      );
    });
    addTearDown(transport.close);
    final api = ApiClient(
      origin: Uri.parse('https://example.test'),
      client: transport,
      accessToken: () async => 'test-token',
    );

    await openEvents(
      api,
      transport,
      ['voice-rooms', 'feed'],
      query: {'targetLanguage': 'fr'},
    ).toList();
  });
}
