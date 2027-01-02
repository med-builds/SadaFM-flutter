import 'dart:async';

import 'package:auth0_flutter/auth0_flutter.dart'
    show WebAuthenticationException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/app.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/models/profile_creation.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/onboarding_form.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

class _FakeAuth implements NativeAuth {
  _FakeAuth({this.subject, this.name, this.signInError});

  String? subject;
  String? name;
  Object? signInError;
  Completer<String?>? restoreGate;
  String? lastUiLocale;

  @override
  final config = const MobileConfiguration(
    'tenant.test',
    'native',
    'aud',
    'https://user.test',
    'https://rooms.test',
  );

  @override
  String? get displayName => name;

  @override
  Future<String?> restore() => restoreGate?.future ?? Future.value(subject);

  @override
  Future<String> signIn({bool createAccount = false, String? uiLocale}) async {
    lastUiLocale = uiLocale;
    if (signInError case final error?) throw error;
    return subject ?? 'account';
  }

  @override
  Future<void> signOut() async => subject = null;

  @override
  Future<void> clearLocalSession() async => subject = null;

  @override
  Future<void> renew(String subject) async {}

  @override
  Future<String> token(String subject) async => 'test-access';

  @override
  Future<Map<String, String>> requestHeaders(
    String subject,
    Uri uri,
    String method,
  ) async => {'Authorization': 'DPoP test-access', 'DPoP': 'test-proof'};
}

class _NoProfile extends MemberProfileController {
  @override
  Future<MemberProfile?> build() async => null;

  @override
  Future<bool> create(
    ProfileCreation draft, {
    ({List<int> bytes, String contentType})? avatar,
  }) async => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cold start shows neutral splash, not the welcome page', (
    tester,
  ) async {
    final auth = _FakeAuth()..restoreGate = Completer<String?>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          configurationProvider.overrideWithValue(auth.config),
          nativeAuthProvider.overrideWithValue(auth),
          localStoreProvider.overrideWithValue(MemoryLocalStore()),
        ],
        child: const SadaApp(),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('account-splash')), findsOneWidget);
    expect(find.byKey(const ValueKey('account-entry-sign-in')), findsNothing);

    auth.restoreGate!.complete(null);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('account-splash')), findsNothing);
    expect(find.byKey(const ValueKey('account-entry-sign-in')), findsOneWidget);
    // Illustrative artwork is labelled as such.
    expect(find.text('Illustrative photos'), findsOneWidget);
  });

  testWidgets('pre-auth language switcher relocalizes the welcome page', (
    tester,
  ) async {
    final auth = _FakeAuth();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          configurationProvider.overrideWithValue(auth.config),
          nativeAuthProvider.overrideWithValue(auth),
          localStoreProvider.overrideWithValue(MemoryLocalStore()),
        ],
        child: const SadaApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pre-auth-language')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Français'));
    await tester.pumpAndSettle();
    expect(find.text('Se connecter'), findsOneWidget);
  });

  test('cancelled sign-in is silent; expiry sets the notice', () async {
    final auth = _FakeAuth(
      signInError: const WebAuthenticationException(
        'USER_CANCELLED',
        'cancelled',
        {},
      ),
    );
    final container = ProviderContainer(
      overrides: [
        configurationProvider.overrideWithValue(auth.config),
        nativeAuthProvider.overrideWithValue(auth),
      ],
    );
    addTearDown(container.dispose);
    expect(await container.read(sessionProvider.future), isNull);

    await container.read(sessionProvider.notifier).signIn(uiLocale: 'fr');
    final afterCancel = container.read(sessionProvider);
    expect(afterCancel.hasError, isFalse);
    expect(afterCancel.asData?.value, isNull);
    expect(auth.lastUiLocale, 'fr');

    auth
      ..signInError = null
      ..subject = 'auth0|member';
    await container.read(sessionProvider.notifier).signIn();
    expect(container.read(sessionProvider).asData?.value, 'auth0|member');
    expect(
      container.read(sessionProvider.notifier).sessionExpiredNotice,
      isFalse,
    );

    await container
        .read(sessionProvider.notifier)
        .expireSession('auth0|member');
    expect(container.read(sessionProvider).asData?.value, isNull);
    expect(
      container.read(sessionProvider.notifier).sessionExpiredNotice,
      isTrue,
    );
  });

  testWidgets(
    'onboarding draft persists by subject and name prefills from Auth0',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final store = MemoryLocalStore();
      final auth = _FakeAuth(subject: 'auth0|one', name: 'Hana Auth');

      // The account gate only mounts onboarding after the session resolves;
      // mirror that by resolving it before pumping the form.
      Future<Widget> app(_FakeAuth auth) async {
        final container = ProviderContainer(
          overrides: [
            configurationProvider.overrideWithValue(auth.config),
            nativeAuthProvider.overrideWithValue(auth),
            localStoreProvider.overrideWithValue(store),
            memberProfileProvider.overrideWith(_NoProfile.new),
          ],
        );
        addTearDown(container.dispose);
        await container.read(sessionProvider.future);
        return UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: OnboardingForm(),
          ),
        );
      }

      await tester.pumpWidget(await app(auth));
      await tester.pumpAndSettle();
      final name = find.byKey(const ValueKey('onboarding-name'));
      // Prefilled from the Auth0 profile name.
      expect(tester.widget<TextFormField>(name).controller!.text, 'Hana Auth');

      await tester.enterText(name, 'Hana Draft');
      await tester.tap(find.byType(ChoiceChip).first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(store.values.keys.single, startsWith('onboarding_draft_v1_'));

      // Remount (process restart): draft restored for the same subject.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(await app(auth));
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(name).controller!.text, 'Hana Draft');

      // A different account on the same device sees none of it.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        await app(_FakeAuth(subject: 'auth0|two', name: 'Other Person')),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(name).controller!.text,
        'Other Person',
      );
    },
  );
}
