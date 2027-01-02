import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const credentials = MethodChannel(
    'auth0.com/auth0_flutter/credentials_manager',
  );
  const dpop = MethodChannel('auth0.com/auth0_flutter/dpop');
  const webAuth = MethodChannel('auth0.com/auth0_flutter/web_auth');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const configuration = MobileConfiguration(
    'tenant.example',
    'native-client',
    'https://api.example',
    'https://sadafm.com',
    'https://sadafm.com',
  );
  late String tokenType;
  late String subject;
  late bool stored;
  late List<MethodCall> credentialCalls;
  late List<MethodCall> proofCalls;

  Map<String, Object?> response() => {
    'idToken': 'fixture-id',
    'accessToken': 'fixture-access',
    'refreshToken': 'fixture-refresh',
    'expiresAt': '2030-01-01T00:00:00Z',
    'scopes': ['openid', 'offline_access'],
    'userProfile': {'sub': subject},
    'tokenType': tokenType,
  };

  setUp(() {
    tokenType = 'DPoP';
    subject = 'auth0|fixture';
    stored = true;
    credentialCalls = [];
    proofCalls = [];
    messenger.setMockMethodCallHandler(credentials, (call) async {
      credentialCalls.add(call);
      return switch (call.method) {
        'credentialsManager#hasValidCredentials' => stored,
        'credentialsManager#getCredentials' => response(),
        'credentialsManager#renewCredentials' => response(),
        'credentialsManager#saveCredentials' => true,
        'credentialsManager#clearCredentials' => true,
        _ => throw StateError('Unexpected credentials call'),
      };
    });
    messenger.setMockMethodCallHandler(dpop, (call) async {
      proofCalls.add(call);
      return switch (call.method) {
        'dpop#getDPoPHeaders' => {
          'authorization': 'DPoP fixture-access',
          'dpop': 'fixture-proof-${proofCalls.length}',
        },
        'dpop#clearDPoPKey' => null,
        _ => throw StateError('Unexpected proof call'),
      };
    });
    messenger.setMockMethodCallHandler(webAuth, (call) async {
      if (call.method == 'webAuth#login') return response();
      throw PlatformException(code: 'fixture-logout-failed');
    });
  });

  tearDown(() {
    for (final channel in [credentials, dpop, webAuth]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('a fresh install remains signed out until a real login', () async {
    stored = false;
    final auth = NativeAuth(configuration);
    expect(await auth.restore(), isNull);
    expect(
      credentialCalls.single.method,
      'credentialsManager#hasValidCredentials',
    );
    expect(proofCalls, isEmpty);
    expect(await auth.signIn(), subject);
    expect(credentialCalls.last.method, 'credentialsManager#saveCredentials');
  });

  test('restores a DPoP session and signs each exact API request', () async {
    final auth = NativeAuth(configuration);
    expect(await auth.restore(), subject);
    final uri = Uri.parse(
      'https://sadafm.com/api/v1/users/me?include=languages',
    );
    for (final method in ['get', 'patch']) {
      final headers = await auth.requestHeaders(subject, uri, method);
      expect(headers['authorization'], 'DPoP fixture-access');
      expect(headers['dpop'], 'fixture-proof-${proofCalls.length}');
      expect(proofCalls.last.arguments, {
        'url': uri.toString(),
        'method': method.toUpperCase(),
        'accessToken': 'fixture-access',
        'tokenType': 'DPoP',
      });
    }
    expect(proofCalls, hasLength(2));
    expect(
      credentialCalls.where(
        (call) => call.method == 'credentialsManager#getCredentials',
      ),
      hasLength(3),
    );
  });

  test(
    'rejects a different account before asking the SDK for a proof',
    () async {
      final auth = NativeAuth(configuration);
      await expectLater(
        auth.requestHeaders(
          'auth0|different',
          Uri.parse(configuration.userOrigin),
          'GET',
        ),
        throwsStateError,
      );
      expect(proofCalls, isEmpty);
    },
  );

  test(
    'rejects Bearer credentials and clears an obsolete stored session',
    () async {
      tokenType = 'Bearer';
      final auth = NativeAuth(configuration);
      expect(await auth.restore(), isNull);
      expect(
        credentialCalls.last.method,
        'credentialsManager#clearCredentials',
      );
      expect(proofCalls.single.method, 'dpop#clearDPoPKey');
      await expectLater(
        auth.requestHeaders(
          subject,
          Uri.parse(configuration.userOrigin),
          'GET',
        ),
        throwsStateError,
      );
      expect(proofCalls, hasLength(1));
    },
  );

  test(
    'does not allow a Bearer login even when Auth0 returns credentials',
    () async {
      tokenType = 'Bearer';
      await expectLater(NativeAuth(configuration).signIn(), throwsStateError);
      expect(
        credentialCalls.last.method,
        'credentialsManager#clearCredentials',
      );
      expect(proofCalls.single.method, 'dpop#clearDPoPKey');
    },
  );

  test('clears local credentials and key when browser logout fails', () async {
    await expectLater(
      NativeAuth(configuration).signOut(),
      throwsA(isA<Exception>()),
    );
    expect(credentialCalls.last.method, 'credentialsManager#clearCredentials');
    expect(proofCalls.single.method, 'dpop#clearDPoPKey');
  });

  test('renew forces a refresh-token grant for the same account', () async {
    final auth = NativeAuth(configuration);
    await auth.renew(subject);
    expect(
      credentialCalls.single.method,
      'credentialsManager#renewCredentials',
    );
    await expectLater(auth.renew('auth0|different'), throwsStateError);
  });

  test('clearLocalSession drops credentials and key without logout', () async {
    // The web-auth mock throws on logout, so completing proves no browser
    // logout round-trip happened.
    await NativeAuth(configuration).clearLocalSession();
    expect(
      credentialCalls.single.method,
      'credentialsManager#clearCredentials',
    );
    expect(proofCalls.single.method, 'dpop#clearDPoPKey');
  });

  test(
    'sign-in sends ui_locales and remembers a usable profile name',
    () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(webAuth, (call) async {
        calls.add(call);
        final result = response();
        (result['userProfile'] as Map)['name'] = 'Hana Example';
        return result;
      });
      final auth = NativeAuth(configuration);
      await auth.signIn(uiLocale: 'fr');
      final options = calls.single.arguments as Map;
      expect(options['parameters'], {'ui_locales': 'fr'});
      expect(options['scopes'], contains('profile'));
      expect(auth.displayName, 'Hana Example');
    },
  );

  test('an email-shaped Auth0 name is never used as a display name', () async {
    messenger.setMockMethodCallHandler(webAuth, (call) async {
      final result = response();
      (result['userProfile'] as Map)['name'] = 'hana@example.com';
      return result;
    });
    final auth = NativeAuth(configuration);
    await auth.signIn();
    expect(auth.displayName, isNull);
  });

  test('expireSession drops only the rejected account to signed out', () async {
    final container = ProviderContainer(
      overrides: [
        configurationProvider.overrideWithValue(configuration),
        nativeAuthProvider.overrideWithValue(NativeAuth(configuration)),
      ],
    );
    addTearDown(container.dispose);
    expect(await container.read(sessionProvider.future), subject);

    final session = container.read(sessionProvider.notifier);
    await session.expireSession('auth0|different');
    expect(container.read(sessionProvider).asData?.value, subject);
    expect(
      credentialCalls.where(
        (call) => call.method == 'credentialsManager#clearCredentials',
      ),
      isEmpty,
    );

    await session.expireSession(subject);
    expect(container.read(sessionProvider).asData?.value, isNull);
    expect(credentialCalls.last.method, 'credentialsManager#clearCredentials');
    expect(proofCalls.single.method, 'dpop#clearDPoPKey');
  });
}
