import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/solo_room_keepalive.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

class _ConnectedVoice extends LiveVoice {
  _ConnectedVoice(super.api);

  @override
  bool get connected => true;
}

Map<String, dynamic> _snapshot({
  String role = 'HOST',
  int participantCount = 1,
}) => {
  'role': role,
  'isModerator': false,
  'room': {
    'id': 'room',
    'title': 'Practice',
    'hostId': 'host',
    'targetLanguage': 'ar',
    'participantCount': participantCount,
    'maxStageSeats': 4,
  },
  'snapshot': <String, dynamic>{},
};

void main() {
  testWidgets('solo host can retry Stay live in Arabic at 320px', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var failKeepalive = true;
    var keepaliveCalls = 0;
    final client = MockClient((request) async {
      expect(request.headers['authorization'], 'Bearer token');
      if (request.url.path == '/api/v1/voice-rooms/room/keepalive') {
        expect(request.method, 'POST');
        expect(request.bodyBytes, isEmpty);
        keepaliveCalls++;
        return failKeepalive ? http.Response('', 503) : http.Response('', 204);
      }
      if (request.url.path ==
          '/api/v1/voice-rooms/room/participants/snapshot') {
        return http.Response(jsonEncode(_snapshot()), 200);
      }
      return http.Response('', 404);
    });
    final voice =
        _ConnectedVoice(
            RoomApi(
              ApiClient(
                origin: Uri.https('rooms.test'),
                client: client,
                accessToken: () async => 'token',
              ),
            ),
          )
          ..roomId = 'room'
          ..joined = JoinedRoom.fromJson(_snapshot())
          ..fresh = true
          ..soloRoomIdleWarning = (
            targetUserId: 'host',
            extensionMinutes: null,
          );
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: SoloRoomKeepalive(
            voice: voice,
            room: voice.joined!,
            myId: 'host',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(
      find.text('ستُغلق هذه الغرفة خلال 60 ثانية إذا لم ينضم أحد.'),
      findsOneWidget,
    );
    expect(find.text('أبقِ الغرفة مفتوحة'), findsOneWidget);
    await tester.tap(find.text('أبقِ الغرفة مفتوحة'));
    await tester.pump();
    await tester.pump();
    expect(voice.error, isA<ApiFailure>());
    expect(voice.soloRoomIdleWarning?.targetUserId, 'host');
    expect(find.text('أبقِ الغرفة مفتوحة'), findsOneWidget);
    expect(tester.takeException(), isNull);

    failKeepalive = false;
    await tester.tap(find.text('أبقِ الغرفة مفتوحة'));
    await tester.pump();
    await tester.pump();
    expect(keepaliveCalls, 2);
    expect(voice.soloRoomIdleWarning?.targetUserId, isNull);
    // A 204 does not prove a grant, so the copy never promises the room
    // will stay open.
    expect(find.text('تم إرسال طلب التمديد.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'server extension minutes and exhaustion are reflected without a false confirmation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var calls = 0;
      final voice =
          _ConnectedVoice(
              RoomApi(
                ApiClient(
                  origin: Uri.https('rooms.test'),
                  client: MockClient((request) async {
                    if (request.method == 'POST') {
                      expect(
                        request.url.path,
                        '/api/v1/voice-rooms/room/keepalive',
                      );
                      calls++;
                      return http.Response('', 204);
                    }
                    return http.Response(jsonEncode(_snapshot()), 200);
                  }),
                  accessToken: () async => 'token',
                ),
              ),
            )
            ..roomId = 'room'
            ..joined = JoinedRoom.fromJson(_snapshot())
            ..fresh = true;
      addTearDown(voice.dispose);

      Future<void> render(int minutes) async {
        voice.soloRoomIdleWarning = (
          targetUserId: 'host',
          extensionMinutes: minutes,
        );
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: ListenableBuilder(
                listenable: voice,
                builder: (_, _) => SoloRoomKeepalive(
                  voice: voice,
                  room: voice.joined!,
                  myId: 'host',
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect(tester.takeException(), isNull);
      }

      await render(5);
      expect(
        find.text(
          'Stay live adds 5 min. The room closes in 60s if no one joins.',
        ),
        findsOneWidget,
      );
      expect(find.text('Stay live for 5 min'), findsOneWidget);
      await tester.tap(find.text('Stay live for 5 min'));
      await tester.pump();
      await tester.pump();
      expect(calls, 1);
      expect(find.text('Stay live request sent.'), findsOneWidget);
      expect(find.text('Your room will stay open.'), findsNothing);

      await render(10);
      expect(
        find.text(
          'Stay live adds 10 min. The room closes in 60s if no one joins.',
        ),
        findsOneWidget,
      );
      expect(find.text('Stay live for 10 min'), findsOneWidget);
      await render(0);
      expect(
        find.text(
          'No extensions left. The room closes in 60s if no one joins.',
        ),
        findsOneWidget,
      );
      expect(find.text('Stay live for 10 min'), findsNothing);
      expect(find.text('Stay live'), findsNothing);
      expect(await voice.keepSoloRoomAlive('host'), isFalse);
      expect(calls, 1);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('warning is hidden from non-hosts but not by participant count', (
    tester,
  ) async {
    final voice = _ConnectedVoice(
      RoomApi(
        ApiClient(
          origin: Uri.https('rooms.test'),
          client: MockClient((_) async => http.Response('', 204)),
          accessToken: () async => 'token',
        ),
      ),
    )..soloRoomIdleWarning = (targetUserId: 'host', extensionMinutes: null);
    addTearDown(voice.dispose);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SoloRoomKeepalive(
            voice: voice,
            room: JoinedRoom.fromJson(_snapshot(role: 'SPEAKER')),
            myId: 'host',
          ),
        ),
      ),
    );
    expect(find.byType(Card), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SoloRoomKeepalive(
            voice: voice,
            room: JoinedRoom.fromJson(_snapshot(participantCount: 2)),
            myId: 'host',
          ),
        ),
      ),
    );
    // A lagging participant count must not hide the server warning.
    expect(find.byType(Card), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
