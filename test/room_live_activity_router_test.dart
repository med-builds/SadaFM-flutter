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
}
