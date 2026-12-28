import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/live_router.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/chats/presentation/providers/dm_providers.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_live_activity_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/screens/live_room_screen.dart';

import 'package:sadafm_mobile/l10n/app_localizations.dart';

class _Session extends AccountSession {
  @override
  Future<String?> build() async => 'viewer';
}

class _Viewer extends MemberProfileController {
  @override
  Future<MemberProfile?> build() async =>
      const MemberProfile('viewer', 'Viewer', 'viewer', 'en', ['fr'], '', null);
}

class _Voice extends LiveVoice {
  _Voice(super.api);
  int joins = 0;
  bool active = false;
  RoomLiveActivityKind? responseKind;
  @override
  bool get connected => active;
  @override
  RoomLiveActivityStatus? get roomLiveActivityStatus => active
      ? selectRoomLiveActivity(
          fresh: true,
          reconnecting: false,
          listener: false,
          microphoneOn: false,
          nowMillis: 1000,
          yourTurn: responseKind == null,
          response: responseKind == null
              ? null
              : (kind: responseKind!, deadline: 5000, startedAt: 500),
        )
      : null;
  @override
  Future<void> connect(String id) async => joins++;
}

void main() {
  testWidgets('a stale native leave URL returns to discovery without joining', (
    tester,
  ) async {
    final api = ApiClient(
      origin: Uri.https('service.test'),
      client: MockClient((request) async => http.Response('{}', 404)),
      accessToken: () async => 'fixture',
    );
    final voice = _Voice(RoomApi(api));
    addTearDown(voice.dispose);
    final container = ProviderContainer(
      overrides: [
        configurationProvider.overrideWithValue(
          const MobileConfiguration(
            'auth.test',
            'fixture',
            'https://service.test',
            'https://service.test',
            'https://rooms.test',
          ),
        ),
        sessionProvider.overrideWith(_Session.new),
        memberProfileProvider.overrideWith(_Viewer.new),
        userClientProvider.overrideWithValue(api),
        roomClientProvider.overrideWithValue(api),
        liveVoiceProvider.overrideWithValue(voice),
        inboxEventsProvider.overrideWith((_) => const Stream.empty()),
        unreadCountProvider.overrideWith((_) async => 0),
        dmUnreadProvider.overrideWith((_) async => 0),
        liveDirectoryProvider.overrideWith((_, _) => const Stream.empty()),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(liveRouterProvider);
    router.go('sadafm-live://room/active-room?session=expired&action=leave');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          routerConfig: router,
          theme: SadaTheme.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.path, '/rooms');
    expect(voice.joins, 0);
    expect(voice.roomId, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  for (final (name, kind, action, expectedActivity, expectedPoll) in [
    ('current turn', null, 'turn', true, false),
    (
      'current poll response',
      RoomLiveActivityKind.poll,
      'activity&kind=poll',
      true,
      true,
    ),
    (
      'current quiz response',
      RoomLiveActivityKind.quiz,
      'activity&kind=quiz',
      true,
      false,
    ),
    (
      'stale other activity',
      RoomLiveActivityKind.quiz,
      'activity&kind=poll',
      false,
      false,
    ),
  ]) {
    testWidgets('$name uses the safe resume-only route', (tester) async {
      final api = ApiClient(
        origin: Uri.https('service.test'),
        client: MockClient((request) async => http.Response('{}', 404)),
        accessToken: () async => 'fixture',
      );
      final voice = _Voice(RoomApi(api))
        ..active = true
        ..responseKind = kind
        ..roomId = 'room';
      final writes = <Map>[];
      final activity = RoomLiveActivityBridge(
        enabled: true,
        send: (method, args) async {
          if (method == 'sync') writes.add(args! as Map);
        },
      );
      addTearDown(activity.dispose);
      activity.sync(
        voice,
        'room',
        voice.roomLiveActivityStatus,
        refresh: () {},
      );
      await tester.pump();
      await activity.settled;
      final token = writes.single['token'];
      addTearDown(voice.dispose);
      final container = ProviderContainer(
        overrides: [
          configurationProvider.overrideWithValue(
            const MobileConfiguration(
              'auth.test',
              'fixture',
              'https://service.test',
              'https://service.test',
              'https://rooms.test',
            ),
          ),
          sessionProvider.overrideWith(_Session.new),
          memberProfileProvider.overrideWith(_Viewer.new),
          userClientProvider.overrideWithValue(api),
          roomClientProvider.overrideWithValue(api),
          liveVoiceProvider.overrideWithValue(voice),
          roomLiveActivityProvider.overrideWithValue(activity),
          inboxEventsProvider.overrideWith((_) => const Stream.empty()),
          unreadCountProvider.overrideWith((_) async => 0),
          dmUnreadProvider.overrideWith((_) async => 0),
          liveDirectoryProvider.overrideWith((_, _) => const Stream.empty()),
        ],
      );
      addTearDown(container.dispose);
      final router = container.read(liveRouterProvider);
      router.go('sadafm-live://room/active-room?session=$token&action=$action');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            routerConfig: router,
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(router.routeInformationProvider.value.uri.path, '/room/room');
      expect(
        router.routeInformationProvider.value.uri.queryParameters['resume'],
        '1',
      );
      expect(voice.joins, 0);
      expect(voice.roomId, 'room');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      final screen = tester.widget<LiveRoomScreen>(find.byType(LiveRoomScreen));
      expect(screen.resumeOnly, isTrue);
      expect(screen.openActivity, expectedActivity);
      expect(screen.openPoll, expectedPoll);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    });
  }
}
