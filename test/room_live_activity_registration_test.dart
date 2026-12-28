import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_live_activity_registration.dart';

final firstId = 'a' * 32;
final secondId = 'b' * 32;
final pushToken = 'c' * 64;
final rotatedToken = 'd' * 64;
const fcmToken = 'confirmed_fcm:abc';

RoomApi apiFor(Future<http.Response> Function(http.Request) handle) => RoomApi(
  ApiClient(
    origin: Uri.https('rooms.test'),
    client: MockClient(handle),
    accessToken: () async => 'owner-token',
  ),
);

void main() {
  test(
    'only an opted-in confirmed device and current activity token register',
    () async {
      final writes = <http.Request>[];
      final api = apiFor((request) async {
        writes.add(request);
        return http.Response('', 204);
      });
      final registration = RoomLiveActivityRegistration();
      registration.bind(
        api: api,
        roomId: 'room',
        activityId: firstId,
        fcmToken: null,
      );
      expect(registration.canRequestToken, isFalse);
      registration.receiveToken(firstId, pushToken);
      await registration.settled;
      expect(writes, isEmpty);
      registration.bind(
        api: api,
        roomId: 'room',
        activityId: firstId,
        fcmToken: fcmToken,
      );
      await registration.settled;
      expect(writes.single.method, 'PUT');
      expect(
        writes.single.url.path,
        '/api/v1/voice-rooms/room/live-activities/$firstId',
      );
      expect(writes.single.headers['authorization'], 'Bearer owner-token');
      expect(jsonDecode(writes.single.body), {
        'fcmToken': fcmToken,
        'pushToken': pushToken,
      });
      registration.receiveToken(firstId, pushToken);
      registration.receiveToken(secondId, rotatedToken);
      registration.receiveToken(firstId, 'not-a-hex-token');
      await registration.settled;
      expect(writes, hasLength(1));
      registration.receiveToken(firstId, rotatedToken);
      await registration.settled;
      expect(writes, hasLength(2));
      expect(jsonDecode(writes.last.body)['pushToken'], rotatedToken);
      registration.dismissed(firstId);
      registration.receiveToken(firstId, pushToken);
      await registration.settled;
      expect(writes.map((e) => e.method), ['PUT', 'PUT', 'DELETE']);
      expect(registration.canRequestToken, isFalse);
    },
  );

  test(
    'revocation follows an ambiguous in-flight PUT before a new room registers',
    () async {
      final requests = <http.Request>[];
      final entered = Completer<void>();
      final reply = Completer<http.Response>();
      final api = apiFor((request) async {
        requests.add(request);
        if (requests.length == 1) {
          entered.complete();
          return reply.future;
        }
        return http.Response('', 204);
      });
      final registration = RoomLiveActivityRegistration();
      registration.bind(
        api: api,
        roomId: 'old',
        activityId: firstId,
        fcmToken: fcmToken,
      );
      registration.receiveToken(firstId, pushToken);
      await entered.future;
      registration.end();
      registration.bind(
        api: api,
        roomId: 'new',
        activityId: secondId,
        fcmToken: fcmToken,
      );
      registration.receiveToken(secondId, rotatedToken);
      reply.complete(http.Response('', 503));
      await registration.settled;
      expect(requests.map((r) => r.method), ['PUT', 'DELETE', 'PUT']);
      expect(
        requests[1].url.path,
        '/api/v1/voice-rooms/old/live-activities/$firstId',
      );
      expect(
        requests[2].url.path,
        '/api/v1/voice-rooms/new/live-activities/$secondId',
      );
    },
  );

  test(
    'device opt-out revokes once and later opt-in cannot revive old binding',
    () async {
      final methods = <String>[];
      final api = apiFor((request) async {
        methods.add(request.method);
        return http.Response('', 204);
      });
      final registration = RoomLiveActivityRegistration();
      void bind(String? token) => registration.bind(
        api: api,
        roomId: 'room',
        activityId: firstId,
        fcmToken: token,
      );
      bind(fcmToken);
      registration.receiveToken(firstId, pushToken);
      await registration.settled;
      bind(null);
      bind(null);
      bind(fcmToken);
      registration.receiveToken(firstId, rotatedToken);
      registration.end();
      await registration.settled;
      expect(methods, ['PUT', 'DELETE']);
    },
  );

  test(
    'unsupported older backend is not retried on room events or resume',
    () async {
      var calls = 0;
      final api = apiFor((request) async {
        calls++;
        return http.Response('', 404);
      });
      final registration = RoomLiveActivityRegistration();
      for (var i = 0; i < 10; i++) {
        registration.bind(
          api: api,
          roomId: 'room',
          activityId: firstId,
          fcmToken: fcmToken,
        );
        registration.receiveToken(firstId, pushToken);
        await registration.settled;
        registration.resume();
      }
      expect(calls, 1);
      registration.end();
      await registration.settled;
      expect(calls, 2);
    },
  );
}
