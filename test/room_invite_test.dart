import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_invite_sheet.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

Map<String, dynamic> _person(
  String id,
  String name,
  String username,
  String language,
) => {
  'id': id,
  'displayName': name,
  'username': username,
  'nativeLanguage': language,
  'avatarUrl': null,
  'followedByMe': false,
};

void main() {
  testWidgets('invite search excludes self and retries a failed room invite', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    final requests = <http.Request>[];
    var inviteAttempts = 0;
    final transport = MockClient((request) async {
      requests.add(request);
      expect(request.headers['authorization'], 'Bearer token');
      if (request.url.path == '/api/v1/users/search') {
        expect(request.method, 'GET');
        expect(request.url.queryParameters, {'q': 'ha', 'size': '30'});
        return http.Response(
          jsonEncode([
            _person('me', 'Sam', 'sam', 'en'),
            _person('guest', 'Hana', 'hana', 'fr'),
            _person('blocked', 'Hajar', 'hajar', 'ar'),
          ]),
          200,
        );
      }
      if (request.url.path == '/api/v1/voice-rooms/room/invite-candidates') {
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), {
          'recipientIds': ['guest', 'blocked'],
        });
        return http.Response(jsonEncode(['guest']), 200);
      }
      if (request.url.path == '/api/v1/voice-rooms/room/invites') {
        inviteAttempts++;
        expect(request.method, 'POST');
        expect(jsonDecode(request.body), {'targetUserId': 'guest'});
        return inviteAttempts == 1
            ? http.Response('', 503)
            : http.Response('', 204);
      }
      return http.Response('', 404);
    });
    addTearDown(transport.close);
    final api = ApiClient(
      origin: Uri.https('service.test'),
      client: transport,
      accessToken: () async => 'token',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userClientProvider.overrideWithValue(api),
          roomClientProvider.overrideWithValue(api),
          configurationProvider.overrideWithValue(
            const MobileConfiguration(
              '',
              '',
              '',
              'https://service.test',
              'https://service.test',
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData.dark(useMaterial3: true),
          home: Scaffold(
            body: RoomInviteSheet(
              myId: 'me',
              roomId: 'room',
              onInvite: (memberId) async {
                await RoomApi(api).inviteToRoom('room', memberId);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('ابحث بالاسم أو اسم المستخدم لإرسال دعوة.'),
      findsOneWidget,
    );
    // Empty query tries followed-people suggestions; the profile read
    // fails here, so the search prompt remains and no invite is checked.
    expect(
      requests.where((r) => r.url.path.endsWith('/invite-candidates')),
      isEmpty,
    );

    await tester.enterText(find.byType(TextField), 'ha');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Hana'), findsOneWidget);
    expect(find.text('Sam'), findsNothing);
    expect(find.text('Hajar'), findsNothing);
    expect(
      requests.where((r) => r.url.path.endsWith('/invite-candidates')),
      hasLength(1),
    );
    expect(
      requests
          .firstWhere((r) => r.url.path == '/api/v1/users/search')
          .url
          .queryParameters,
      {'q': 'ha', 'size': '30'},
    );

    await tester.tap(find.text('أرسل دعوة'));
    await tester.pumpAndSettle();
    expect(inviteAttempts, 1);
    expect(find.text('Hana'), findsOneWidget);
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('إعادة المحاولة'));
    await tester.pumpAndSettle();
    expect(inviteAttempts, 2);
    expect(find.text('تم إرسال طلب دعوة الغرفة.'), findsOneWidget);
    expect(find.text('أرسل دعوة'), findsNothing);
    expect(find.text('تمت الدعوة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final (title, status, type, expected) in [
    ('already sent', 429, 'room-invitation-already-sent', 'Invited'),
    ('privacy changed', 403, 'room-invitation-unavailable', "Can't invite"),
    ('ordinary throttle', 429, 'poll-vote-too-fast', 'Try again'),
  ]) {
    testWidgets('invite handles $title without confusing delivery states', (
      tester,
    ) async {
      var sends = 0;
      var checks = 0;
      final transport = MockClient((request) async {
        if (request.url.path.endsWith('/search')) {
          return http.Response(
            jsonEncode([_person('guest', 'Hana', 'hana', 'fr')]),
            200,
          );
        }
        if (request.url.path.endsWith('/invite-candidates')) {
          checks++;
          return http.Response('["guest"]', 200);
        }
        if (request.url.path.endsWith('/invites')) {
          sends++;
          return http.Response(
            jsonEncode({'type': 'urn:SadaFM:live-communication:problem:$type'}),
            status,
          );
        }
        return http.Response('', 404);
      });
      addTearDown(transport.close);
      final api = ApiClient(
        origin: Uri.https('service.test'),
        client: transport,
        accessToken: () async => 'token',
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userClientProvider.overrideWithValue(api),
            roomClientProvider.overrideWithValue(api),
            configurationProvider.overrideWithValue(
              const MobileConfiguration(
                '',
                '',
                '',
                'https://service.test',
                'https://service.test',
              ),
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: RoomInviteSheet(
                myId: 'me',
                roomId: 'room',
                onInvite: (id) async {
                  await RoomApi(api).inviteToRoom('room', id);
                },
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'ha');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send invite'));
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget);
      expect(sends, 1);
      expect(checks, 1);
      if (title != 'ordinary throttle') {
        expect(find.text('Send invite'), findsNothing);
        expect(find.text('Try again'), findsNothing);
      } else {
        expect(find.text('Invited'), findsNothing);
      }
    });
  }

  test('candidate response cannot insert unrequested identities', () async {
    final transport = MockClient((_) async => http.Response('["other"]', 200));
    addTearDown(transport.close);
    final api = RoomApi(
      ApiClient(
        origin: Uri.https('service.test'),
        client: transport,
        accessToken: () async => 'token',
      ),
    );
    await expectLater(
      api.inviteCandidates('room', {'guest'}),
      throwsFormatException,
    );
  });
  testWidgets('failed eligibility never exposes an unverified invite action', (
    tester,
  ) async {
    var checks = 0;
    var sends = 0;
    final transport = MockClient((request) async {
      if (request.url.path.endsWith('/search')) {
        return http.Response(
          jsonEncode([_person('guest', 'Hana', 'hana', 'fr')]),
          200,
        );
      }
      if (request.url.path.endsWith('/invite-candidates')) {
        checks++;
        return checks == 1 ? http.Response('', 503) : http.Response('[]', 200);
      }
      if (request.url.path.endsWith('/invites')) sends++;
      return http.Response('', 404);
    });
    addTearDown(transport.close);
    final api = ApiClient(
      origin: Uri.https('service.test'),
      client: transport,
      accessToken: () async => 'token',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userClientProvider.overrideWithValue(api),
          roomClientProvider.overrideWithValue(api),
          configurationProvider.overrideWithValue(
            const MobileConfiguration(
              '',
              '',
              '',
              'https://service.test',
              'https://service.test',
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RoomInviteSheet(
              myId: 'me',
              roomId: 'room',
              onInvite: (id) async {
                await RoomApi(api).inviteToRoom('room', id);
              },
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'ha');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Hana'), findsNothing);
    expect(find.text('Send invite'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No one available to invite'), findsOneWidget);
    expect(find.text('Hana'), findsNothing);
    expect(find.text('Send invite'), findsNothing);
    expect(checks, 2);
    expect(sends, 0);
  });

  testWidgets('empty query suggests followed people who can be invited', (
    tester,
  ) async {
    final transport = MockClient((request) async {
      if (request.url.path == '/api/v1/users/me/following') {
        return http.Response(
          jsonEncode({
            'content': [
              {..._person('guest', 'Hana', 'hana', 'fr'), 'followedByMe': true},
              {
                ..._person('blocked', 'Hajar', 'hajar', 'ar'),
                'followedByMe': true,
              },
            ],
            'total': 2,
          }),
          200,
        );
      }
      if (request.url.path.endsWith('/invite-candidates')) {
        expect(jsonDecode(request.body), {
          'recipientIds': ['guest', 'blocked'],
        });
        return http.Response(jsonEncode(['guest']), 200);
      }
      return http.Response('', 404);
    });
    addTearDown(transport.close);
    final api = ApiClient(
      origin: Uri.https('service.test'),
      client: transport,
      accessToken: () async => 'token',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userClientProvider.overrideWithValue(api),
          roomClientProvider.overrideWithValue(api),
          memberProfileProvider.overrideWith(_InviteProfileController.new),
          configurationProvider.overrideWithValue(
            const MobileConfiguration(
              '',
              '',
              '',
              'https://service.test',
              'https://service.test',
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: RoomInviteSheet(
              myId: 'me',
              roomId: 'room',
              onInvite: (id) async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('People you follow'), findsOneWidget);
    expect(find.text('Hana'), findsOneWidget);
    expect(find.text('Hajar'), findsNothing);
    expect(find.text('Send invite'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _InviteProfileController extends MemberProfileController {
  @override
  Future<MemberProfile?> build() async =>
      const MemberProfile('me', 'Me', 'me', 'ar', ['fr'], '', null);
}
