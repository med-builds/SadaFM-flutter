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

Map<String, dynamic> _notice(
  String id,
  String title, [
  String createdAt = '2026-12-26T14:00:00Z',
]) => {
  'id': id,
  'createdAt': createdAt,
  'type': 'ROOM_DIRECT_INVITE',
  'title': title,
  'referenceId': 'room-$id',
  'read': true,
};

/// Real backend shape: Micronaut CursoredPage with one cursor per row,
/// elements = [createdAt, id]; the next page starts after the last row, so
/// a page whose last notice is [next] reports hasNext.
http.Response _page(
  List<Map<String, dynamic>> notices, {
  bool hasNext = false,
}) => http.Response(
  jsonEncode({
    'content': notices,
    'pageable': {'size': 20},
    'cursors': [
      for (final notice in notices)
        {
          'elements': [notice['createdAt'], notice['id']],
        },
    ],
    'hasNext': hasNext,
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
          return _page([
            _notice('old', 'Latest invitation', oldCursor.time),
          ], hasNext: true);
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
            _notice(
              changed ? 'new' : 'old',
              'Latest invitation',
              changed ? newCursor.time : oldCursor.time,
            ),
          ], hasNext: true),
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
      (_) async =>
          _page([_notice('old', 'Invite', oldCursor.time)], hasNext: true),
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

  test('more than 20 alerts paginate through the cursors array', () async {
    // 25 notices newest-first; the first page holds 20 and its last row's
    // cursor is the boundary for the remaining 5.
    final all = [
      for (var i = 0; i < 25; i++)
        _notice(
          'notice-$i',
          'Invitation $i',
          DateTime.utc(
            2026,
            12,
            26,
            14,
          ).subtract(Duration(minutes: i)).toIso8601String(),
        ),
    ];
    final requests = <Map<String, String>>[];
    final client = MockClient((r) async {
      requests.add(r.url.queryParameters);
      final afterId = r.url.queryParameters['afterId'];
      if (afterId == null) return _page(all.take(20).toList(), hasNext: true);
      expect(afterId, 'notice-19');
      expect(r.url.queryParameters['afterCreatedAt'], all[19]['createdAt']);
      return _page(all.skip(20).toList());
    });
    addTearDown(client.close);
    final container = ProviderContainer(
      overrides: [userClientProvider.overrideWithValue(_api(client))],
    );
    addTearDown(container.dispose);

    final first = await container.read(inboxPageProvider(null).future);
    expect(first.items, hasLength(20));
    expect(first.next, (time: all[19]['createdAt'] as String, id: 'notice-19'));

    final second = await container.read(inboxPageProvider(first.next).future);
    expect(second.items.map((item) => item.id), [
      'notice-20',
      'notice-21',
      'notice-22',
      'notice-23',
      'notice-24',
    ]);
    expect(second.next, isNull);
    expect(requests, hasLength(2));
  });
}
