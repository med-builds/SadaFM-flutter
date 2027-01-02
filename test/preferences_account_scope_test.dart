import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';

http.Response _preferences(String locale, bool receipt) => http.Response(
  jsonEncode({
    'theme': 'LIGHT',
    'uiLanguage': locale,
    'privacy': {'showReadReceipts': receipt},
  }),
  200,
);

ApiClient _api(MockClient client) => ApiClient(
  origin: Uri.https('preferences.test'),
  accessToken: () async => 'token',
  client: client,
);

void main() {
  for (final fails in [false, true]) {
    test(
      'pending and queued writes cannot cross accounts (failure: $fails)',
      () async {
        final oldResponse = Completer<http.Response>();
        final oldStarted = Completer<void>();
        final oldClient = MockClient((request) async {
          if (request.method == 'GET') return _preferences('fr', true);
          expect(request.method, 'PATCH');
          oldStarted.complete();
          return oldResponse.future;
        });
        final newResponse = Completer<http.Response>();
        final newStarted = Completer<void>();
        var newReads = 0;
        var newWrites = 0;
        final newClient = MockClient((request) async {
          if (request.method == 'GET') {
            newReads++;
            return _preferences('en', true);
          }
          expect(request.method, 'PATCH');
          newWrites++;
          if (newWrites == 1) {
            newStarted.complete();
            return newResponse.future;
          }
          return _preferences('ar', false);
        });
        addTearDown(oldClient.close);
        addTearDown(newClient.close);
        final container = ProviderContainer(
          overrides: [userClientProvider.overrideWithValue(_api(oldClient))],
        );
        addTearDown(container.dispose);
        final receipts = container.listen(
          readReceiptSharingProvider,
          (_, _) {},
        );
        await container.read(accountPreferencesProvider.future);
        expect(receipts.read(), isTrue);
        final controller = container.read(accountPreferencesProvider.notifier);
        final first = controller.savePreferences(showReadReceipts: false);
        final rejectedFirst = expectLater(first, throwsA(isA<StateError>()));
        await oldStarted.future;
        final queued = controller.resetPreferences();
        final rejectedQueued = expectLater(queued, throwsA(isA<StateError>()));
        expect(receipts.read(), isFalse);

        container.updateOverrides([
          userClientProvider.overrideWithValue(_api(newClient)),
        ]);
        expect(
          (await container.read(accountPreferencesProvider.future))
              .locale
              .languageCode,
          'en',
        );
        expect(
          receipts.read(),
          isTrue,
          reason: 'Old account privacy writes cannot suspend consent for the new account',
        );

        final newController = container.read(
          accountPreferencesProvider.notifier,
        );
        final current = newController.savePreferences(showReadReceipts: false);
        await newStarted.future;
        expect(receipts.read(), isFalse);
        final last = newController.savePreferences(language: 'ar');

        oldResponse.complete(
          fails ? http.Response('', 503) : _preferences('fr', false),
        );
        await Future.wait([rejectedFirst, rejectedQueued]);
        expect(
          newWrites,
          1,
          reason: 'Old completion must not release the new account write lock',
        );
        expect(newReads, 1);
        expect(receipts.read(), isFalse);
        newResponse.complete(_preferences('en', false));
        await Future.wait([current, last]);
        expect(newWrites, 2);
        expect(
          (await container.read(accountPreferencesProvider.future))
              .locale
              .languageCode,
          'ar',
        );
        expect(receipts.read(), isFalse);
      },
    );
  }

  test('a foreground refresh waits for a pending preference write', () async {
    final written = Completer<void>();
    final started = Completer<void>();
    var locale = 'en';
    var reads = 0;
    final httpClient = MockClient((request) async {
      if (request.method == 'GET') {
        reads++;
        return _preferences(locale, false);
      }
      started.complete();
      await written.future;
      locale = 'fr';
      return _preferences(locale, false);
    });
    addTearDown(httpClient.close);
    final container = ProviderContainer(
      overrides: [userClientProvider.overrideWithValue(_api(httpClient))],
    );
    addTearDown(container.dispose);
    container.listen(accountPreferencesProvider, (_, _) {});
    await container.read(accountPreferencesProvider.future);
    final save = container
        .read(accountPreferencesProvider.notifier)
        .savePreferences(language: 'fr');
    await started.future;
    final refresh = container.refresh(accountPreferencesProvider.future);
    await Future<void>.delayed(Duration.zero);
    expect(reads, 1);
    written.complete();
    await save;
    await refresh;
    expect(
      (await container.read(accountPreferencesProvider.future))
          .locale
          .languageCode,
      'fr',
    );
  });
  test('an earlier refresh response cannot overwrite a saved change', () async {
    final stale = Completer<http.Response>();
    final started = Completer<void>();
    var reads = 0;
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        if (++reads == 2) {
          started.complete();
          return stale.future;
        }
        return _preferences(reads == 1 ? 'en' : 'fr', false);
      }
      return _preferences('fr', false);
    });
    addTearDown(client.close);
    final container = ProviderContainer(
      overrides: [userClientProvider.overrideWithValue(_api(client))],
    );
    addTearDown(container.dispose);
    container.listen(accountPreferencesProvider, (_, _) {});
    await container.read(accountPreferencesProvider.future);
    final refresh = container.refresh(accountPreferencesProvider.future);
    await started.future;
    await container
        .read(accountPreferencesProvider.notifier)
        .savePreferences(language: 'fr');
    stale.complete(_preferences('en', false));
    await refresh;
    await Future<void>.delayed(Duration.zero);
    expect(
      (await container.read(accountPreferencesProvider.future))
          .locale
          .languageCode,
      'fr',
    );
  });

  test(
    'preferences revalidate with If-None-Match and keep value on 304',
    () async {
      final seenConditions = <String?>[];
      var reads = 0;
      final client = MockClient((request) async {
        expect(request.method, 'GET');
        reads++;
        seenConditions.add(request.headers['If-None-Match']);
        if (reads == 1) {
          return http.Response(
            jsonEncode({
              'theme': 'LIGHT',
              'uiLanguage': 'fr',
              'privacy': {'showReadReceipts': true},
            }),
            200,
            headers: {'etag': '"abc123"'},
          );
        }
        return http.Response('', 304, headers: {'etag': '"abc123"'});
      });
      addTearDown(client.close);
      final container = ProviderContainer(
        overrides: [userClientProvider.overrideWithValue(_api(client))],
      );
      addTearDown(container.dispose);
      container.listen(accountPreferencesProvider, (_, _) {});
      final first = await container.read(accountPreferencesProvider.future);
      expect(first.locale.languageCode, 'fr');
      final refreshed = await container.refresh(
        accountPreferencesProvider.future,
      );
      expect(refreshed.locale.languageCode, 'fr');
      expect(seenConditions, [null, '"abc123"']);
    },
  );
}
