// Controlled service responses for tests only. Exercises the actual
// authenticated router and data adapters; no in-memory preview app.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/app/app.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';

import 'account_journey.dart' show TestLogin;

class _AuthenticatedLogin extends TestLogin {
  @override
  Future<String?> restore() async => 'account';
}

Widget liveAppFixture(
  WidgetTester tester, {
  int roomCount = 0,
  Object Function()? progress,
}) {
  final login = _AuthenticatedLogin();
  final preferences = <String, dynamic>{'theme': 'LIGHT', 'uiLanguage': 'en'};
  final rooms = [
    for (var i = 1; i <= roomCount; i++)
      {
        'id': 'room-$i',
        'title': 'Server room $i',
        'topic': 'Travel',
        'targetLanguage': 'en',
        'participantCount': 2,
        'hostId': 'host-$i',
        'host': {'displayName': 'Host $i'},
      },
  ];
  final transport = MockClient((request) async {
    final path = request.url.path;
    Object? result;
    switch (path) {
      case '/api/v1/users/me':
        result = {
          'id': 'member',
          'displayName': 'Account holder',
          'username': 'member',
          'nativeLanguage': 'fr',
          'learningLanguages': [
            {'languageCode': 'en'},
          ],
          'bio': '',
          'avatarUrl': null,
        };
      case '/api/v1/users/me/preferences':
        if (request.method == 'PATCH') {
          preferences.addAll(jsonDecode(request.body) as Map<String, dynamic>);
        }
        result = preferences;
      case '/api/v1/voice-rooms':
        result = {'content': rooms, 'hasNext': false};
      case '/api/v1/users/matchmaking':
      case '/api/v1/users/explore':
      case '/api/v1/notifications':
        result = {'content': [], 'hasNext': false};
      case '/api/v1/dm/conversations':
        result = {'items': [], 'nextCursor': null};
      case '/api/v1/dm/unread-count':
        result = {'unreadConversations': 2};
      case '/api/v1/notifications/unread-count':
        result = {'count': 0};
      case '/api/v1/engagement-gamification/me' when progress != null:
        result = progress();
      default:
        return http.Response('{}', 404);
    }
    return http.Response(
      jsonEncode(result),
      200,
      headers: {'content-type': 'application/json'},
    );
  });
  addTearDown(transport.close);
  final api = ApiClient(
    origin: Uri.https('service.test'),
    client: transport,
    accessToken: () async => 'test-access',
  );
  return ProviderScope(
    overrides: [
      configurationProvider.overrideWithValue(login.config),
      nativeAuthProvider.overrideWithValue(login),
      userClientProvider.overrideWithValue(api),
      roomClientProvider.overrideWithValue(api),
      inboxEventsProvider.overrideWith((_) => const Stream.empty()),
      liveDirectoryProvider.overrideWith(
        (_, language) => Stream.value(
          LiveDirectoryUpdate(
            rooms.map((r) => ListedRoom.fromJson(r)).toList(),
            const {},
          ),
        ),
      ),
    ],
    child: const SadaApp(),
  );
}
