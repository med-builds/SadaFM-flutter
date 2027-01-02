import 'dart:async';
import 'dart:io';

import 'package:auth0_flutter/auth0_flutter.dart'
    show WebAuthenticationException;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/push_registration.dart';

final configurationProvider = Provider(
  (ref) => const MobileConfiguration.environment(),
);
final nativeAuthProvider = Provider(
  (ref) => NativeAuth(ref.watch(configurationProvider)),
);
final sessionProvider = AsyncNotifierProvider<AccountSession, String?>(
  AccountSession.new,
  retry: (_, _) => null,
);

class AccountSession extends AsyncNotifier<String?> {
  @override
  Future<String?> build() async {
    if (!ref.watch(configurationProvider).configured) return null;
    return ref.watch(nativeAuthProvider).restore();
  }

  /// Set by [expireSession] so the signed-out page can explain why the
  /// member is back there; cleared by the next sign-in attempt or sign-out.
  bool sessionExpiredNotice = false;

  Future<void> signIn({bool createAccount = false, String? uiLocale}) async {
    if (state.isLoading) return;
    sessionExpiredNotice = false;
    state = const AsyncLoading();
    try {
      state = AsyncData(
        await ref
            .read(nativeAuthProvider)
            .signIn(createAccount: createAccount, uiLocale: uiLocale),
      );
    } catch (error, stackTrace) {
      // Backing out of the Auth0 browser sheet is a choice, not a failure:
      // return to the welcome page silently instead of showing an error.
      final cancelled =
          (error is WebAuthenticationException &&
              error.isUserCancelledException) ||
          (error is PlatformException && error.code == 'USER_CANCELLED');
      state = cancelled ? const AsyncData(null) : AsyncError(error, stackTrace);
    }
  }

  bool _signingOut = false;

  /// Terminal-401 path: the service rejected this session even after forced
  /// credential renewal, so drop it locally and let the account gate show the
  /// signed-out page instead of stranding the user on request errors. No
  /// browser logout (the session is already dead server-side) and no push
  /// unregistration (it would need the rejected credentials). A no-op if
  /// the account already changed or signed out, so a stale client's 401
  /// cannot kill a newer session.
  Future<void> expireSession(String subject) async {
    if (_signingOut || state.asData?.value != subject) return;
    _signingOut = true;
    try {
      try {
        await ref.read(nativeAuthProvider).clearLocalSession();
      } catch (_) {
        // The session is already rejected server-side; a local cleanup
        // failure must not strand the member on a dead session.
      }
      sessionExpiredNotice = true;
      state = const AsyncData(null);
    } finally {
      _signingOut = false;
    }
  }

  Future<bool> signOut({bool accountDeleted = false}) async {
    if (state.isLoading || _signingOut) return false;
    sessionExpiredNotice = false;
    _signingOut = true;
    try {
      try {
        await ref
            .read(pushRegistrationProvider)
            .beforeSignOut(accountDeleted: accountDeleted);
      } catch (_) {
        // Deletion is already confirmed by the service; never keep a deleted
        // identity signed in because local device cleanup could not finish.
        if (!accountDeleted) rethrow;
      }
      state = const AsyncLoading();
      state = await AsyncValue.guard(() async {
        await ref.read(nativeAuthProvider).signOut();
        return null;
      });
      return true;
    } finally {
      _signingOut = false;
    }
  }
}

final userClientProvider = Provider(
  (ref) => _client(ref, ref.watch(configurationProvider).userOrigin),
);
final roomClientProvider = Provider(
  (ref) => _client(ref, ref.watch(configurationProvider).roomOrigin),
);

ApiClient _client(Ref ref, String origin) {
  final subject = ref.watch(sessionProvider).requireValue;
  if (subject == null) throw StateError('Sign in required');
  final auth = ref.watch(nativeAuthProvider);
  final config = ref.watch(configurationProvider);
  final transport = http.Client();
  ref.onDispose(transport.close);
  final session = ref.read(sessionProvider.notifier);
  return ApiClient(
    origin: Uri.parse(origin),
    client: transport,
    accessToken: () => auth.token(subject),
    requestHeaders: (uri, method) => auth.requestHeaders(subject, uri, method),
    renewCredentials: () => auth.renew(subject),
    onUnauthorized: () =>
        unawaited(session.expireSession(subject).catchError((Object _) {})),
    allowLocalDevelopmentHttp:
        config.localDevelopment && Platform.isAndroid && kDebugMode,
  );
}
