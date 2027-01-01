import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/discovery/presentation/providers/live_directory_provider.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/live_inbox.dart';
import 'package:sadafm_mobile/features/notifications/presentation/screens/live_alerts_screen.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

const oldCursor = (time: '2026-12-26T12:00:00Z', id: 'old');
const newCursor = (time: '2026-12-26T13:00:00Z', id: 'new');

class _Session extends AccountSession {
  @override
  Future<String?> build() async => 'viewer';
}

class _Viewer extends MemberProfileController {
  @override
  Future<MemberProfile?> build() async =>
      const MemberProfile('viewer', 'Viewer', 'viewer', 'en', ['fr'], '', null);
}

Map<String, dynamic> _notice(String id, String title) => {
  'id': id,
  'createdAt': '2026-12-26T14:00:00Z',
  'type': 'ROOM_DIRECT_INVITE',
  'title': title,
  'referenceId': 'room-$id',
  'read': true,
};

http.Response _page(List<Map<String, dynamic>> notices, [InboxCursor? next]) =>
    http.Response(
      jsonEncode({
        'content': notices,
        'hasNext': next != null,
        if (next != null) ...{
          'nextAfterCreatedAt': next.time,
          'nextAfterId': next.id,
        },
      }),
      200,
    );

ApiClient _api(MockClient client) => ApiClient(
  origin: Uri.https('service.test'),
  client: client,
  accessToken: () async => 'fixture',
);

void main() {
  for (final status in [401, 403, 503]) {
    testWidgets(
      'an inbox page error is handled without stale authorization ($status)',
      (tester) async {
        var fail = false;
        final client = MockClient((r) async {
          if (r.url.path.endsWith('/unread-count')) {
            return http.Response('{"count":0}', 200);
          }
          if (r.url.queryParameters['afterId'] == oldCursor.id) {
            return fail
                ? http.Response('', status)
                : _page([_notice('old-tail', 'Older invitation')]);
          }
          return _page([_notice('head', 'Latest invitation')], oldCursor);
        });
        addTearDown(client.close);
        final api = _api(client);
        final container = ProviderContainer(
          overrides: [
            userClientProvider.overrideWithValue(api),
            roomClientProvider.overrideWithValue(api),
            sessionProvider.overrideWith(_Session.new),
            memberProfileProvider.overrideWith(_Viewer.new),
            inboxEventsProvider.overrideWith((_) => const Stream.empty()),
            liveDirectoryProvider.overrideWith(
              (_, _) => Stream.value(const LiveDirectoryUpdate([], {})),
            ),
          ],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: SadaTheme.light,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const LiveAlertsScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Show more'));
        await tester.pumpAndSettle();
        expect(find.text('Latest invitation'), findsOneWidget);
        expect(find.text('Older invitation'), findsOneWidget);
        fail = true;
        container.invalidate(inboxPageProvider(oldCursor));
        await tester.pumpAndSettle();
        if (status == 503) {
          expect(find.text('Latest invitation'), findsOneWidget);
          expect(find.text('Older invitation'), findsOneWidget);
        } else {
          expect(find.text('Latest invitation'), findsNothing);
          expect(find.text('Older invitation'), findsNothing);
          expect(find.text('Show more'), findsNothing);
        }
        expect(find.text('Try again'), findsOneWidget);
        fail = false;
        await tester.tap(find.text('Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Latest invitation'), findsOneWidget);
        expect(find.text('Older invitation'), findsOneWidget);
      },
    );
  }

  testWidgets(
    'a changed head boundary invalidates only the obsolete cursor suffix',
    (tester) async {
      var changed = false;
      final requests = <String?>[];
      final client = MockClient((r) async {
        if (r.url.path.endsWith('/unread-count')) {
          return http.Response('{"count":0}', 200);
        }
        final after = r.url.queryParameters['afterId'];
        requests.add(after);
        return switch (after) {
          'old' => _page([_notice('tail', 'Obsolete page')]),
          'new' => _page([_notice('tail', 'Fresh older page')]),
          _ => _page([
            _notice('head', 'Latest invitation'),
          ], changed ? newCursor : oldCursor),
        };
      });
      addTearDown(client.close);
      final api = _api(client);
      final container = ProviderContainer(
        overrides: [
          userClientProvider.overrideWithValue(api),
          roomClientProvider.overrideWithValue(api),
          sessionProvider.overrideWith(_Session.new),
          memberProfileProvider.overrideWith(_Viewer.new),
          inboxEventsProvider.overrideWith((_) => const Stream.empty()),
          liveDirectoryProvider.overrideWith(
            (_, _) => Stream.value(const LiveDirectoryUpdate([], {})),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const LiveAlertsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show more'));
      await tester.pumpAndSettle();
      expect(find.text('Obsolete page'), findsOneWidget);
      changed = true;
      container.invalidate(inboxPageProvider(null));
      await tester.pumpAndSettle();
      expect(find.text('Obsolete page'), findsNothing);
      expect(find.text('Latest invitation'), findsOneWidget);
      expect(find.text('Fresh older page'), findsOneWidget);
      expect(requests, [null, 'old', null, 'new']);
    },
  );

  test('a non-advancing server cursor is rejected', () async {
    final client = MockClient(
      (_) async => _page([_notice('x', 'Invite')], oldCursor),
    );
    addTearDown(client.close);
    final container = ProviderContainer(
      overrides: [userClientProvider.overrideWithValue(_api(client))],
    );
    addTearDown(container.dispose);
    await expectLater(
      container.read(inboxPageProvider(oldCursor).future),
      throwsFormatException,
    );
  });
}
