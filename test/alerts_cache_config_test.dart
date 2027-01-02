import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/appearance_seed.dart';
import 'package:sadafm_mobile/app/config_warnings.dart';
import 'package:sadafm_mobile/app/live_router.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/chats/data/dm_local_cache.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

DmConversation _chat(String id) => DmConversation.fromJson({
  'id': id,
  'peerId': 'peer-$id',
  'state': 'ACTIVE',
  'incomingRequest': false,
  'lastMessagePreview': 'hello',
  'lastMessageKind': 'TEXT',
  'lastMessageAt': '2026-12-26T14:00:00Z',
  'muted': false,
  'archived': false,
  'unreadCount': 2,
  'lastReadMessageId': null,
});

void main() {
  test(
    'chats inbox cache round-trips with its timestamp, account-scoped',
    () async {
      final store = MemoryLocalStore();
      final savedAt = DateTime.utc(2026, 12, 26, 15);
      await writeDmInboxCache(
        store,
        'account-a',
        DmInboxTab.primary,
        DmPage([_chat('c1')], 'cursor-1'),
        {
          'peer-c1': DmPeer.fromJson({
            'id': 'peer-c1',
            'displayName': 'Peer One',
            'username': 'peerone',
            'avatarUrl': '/avatars/peer.png',
          }),
        },
        now: savedAt,
      );

      final entry = readDmInboxCache(store, 'account-a', DmInboxTab.primary);
      expect(entry?.savedAt, savedAt);
      expect(entry?.page.items.single.id, 'c1');
      expect(entry?.page.items.single.unreadCount, 2);
      expect(entry?.page.nextCursor, 'cursor-1');
      expect(entry?.peers['peer-c1']?.name, 'Peer One');
      // Another account and another tab see nothing.
      expect(readDmInboxCache(store, 'account-b', DmInboxTab.primary), isNull);
      expect(readDmInboxCache(store, 'account-a', DmInboxTab.requests), isNull);

      await deleteDmInboxCache(store, 'account-a');
      expect(readDmInboxCache(store, 'account-a', DmInboxTab.primary), isNull);
    },
  );

  test('DM drafts persist text/reply but never frozen retries', () async {
    final store = MemoryLocalStore();
    await writeDmDrafts(store, 'account-a', {
      'c1': const DmDraft(text: 'draft text', replyTo: 'm1'),
      'c2': const DmDraft(text: 'sending', clientMsgId: 'retry-id'),
      'c3': const DmDraft(),
    });
    final restored = readDmDrafts(store, 'account-a');
    expect(restored.keys, ['c1']);
    expect(restored['c1']?.text, 'draft text');
    expect(restored['c1']?.replyTo, 'm1');
    expect(restored['c1']?.needsRetry, isFalse);
    expect(readDmDrafts(store, 'account-b'), isEmpty);
  });

  test('appearance seed round-trips and rejects unsupported locales', () async {
    final store = MemoryLocalStore();
    expect(readAppearanceSeed(store), isNull);
    await saveAppearanceSeed(store, ThemeMode.dark, const Locale('ar'));
    final seed = readAppearanceSeed(store);
    expect(seed?.theme, ThemeMode.dark);
    expect(seed?.locale, const Locale('ar'));

    await store.write('appearance_seed_v1', '{"theme":"dark","locale":"de"}');
    expect(readAppearanceSeed(store), isNull);
  });

  test('missing release config warns per group without throwing', () {
    const unconfigured = MobileConfiguration('', '', '', '', '');
    final warnings = missingConfigWarnings(unconfigured, pushConfigured: false);
    expect(warnings, hasLength(3));
    expect(warnings.join('\n'), contains('AUTH0_NATIVE_CLIENT_ID'));
    expect(warnings.join('\n'), contains('FIREBASE_PROJECT_ID'));
    expect(warnings.join('\n'), contains('KLIPY_API_KEY'));

    const configured = MobileConfiguration(
      'tenant.auth0.com',
      'client-id',
      'https://api.example.com',
      'https://sadafm.com',
      'https://sadafm.com',
      klipyApiKey: 'klipy-key',
    );
    expect(missingConfigWarnings(configured, pushConfigured: true), isEmpty);
  });

  test('push locations are validated before navigation', () {
    expect(isValidPushLocation('/alerts'), isTrue);
    expect(
      isValidPushLocation('/chat/123e4567-e89b-12d3-a456-426614174000'),
      isTrue,
    );
    expect(isValidPushLocation('/chat/not-a-uuid'), isFalse);
    expect(isValidPushLocation('/room/123'), isFalse);
    expect(isValidPushLocation('https://evil.example/alerts'), isFalse);
    expect(isValidPushLocation('/alerts?next=/settings'), isFalse);
    expect(isValidPushLocation(''), isFalse);
  });

  testWidgets('unknown route shows the localized error page', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final router = container.read(liveRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: SadaTheme.light,
          locale: const Locale('fr'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    router.go('/no-such-page');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("Cette page n'existe pas"), findsOneWidget);
    expect(find.text('Retour aux salons'), findsOneWidget);
  });
}
