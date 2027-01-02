import 'package:sadafm_mobile/features/notifications/data/notifications_api.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/push_registration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';
import 'package:sadafm_mobile/app/appearance_seed.dart';
import 'package:sadafm_mobile/app/config_warnings.dart';
import 'package:sadafm_mobile/app/live_router.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';

String? _savedSeedMarker;

class SadaApp extends ConsumerStatefulWidget {
  const SadaApp({super.key});

  @override
  ConsumerState<SadaApp> createState() => _SadaAppState();
}

class _SadaAppState extends ConsumerState<SadaApp> {
  /// A push tap that arrived before the session/profile was ready (cold
  /// start). Replayed once the matching member is loaded; dropped if a
  /// different account becomes ready or it goes stale, so a tap can never
  /// navigate a later, unrelated session.
  ({PushOpen open, DateTime at})? _pendingPush;
  bool _pushReplayScheduled = false;

  void _replayPendingPush(String? readyMemberId) {
    final pending = _pendingPush;
    if (pending == null || readyMemberId == null) return;
    if (DateTime.now().difference(pending.at) > const Duration(minutes: 10) ||
        pending.open.accountId != readyMemberId) {
      _pendingPush = null;
      return;
    }
    if (_pushReplayScheduled) return;
    _pushReplayScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pushReplayScheduled = false;
      final current = _pendingPush;
      if (!mounted || current == null) return;
      _pendingPush = null;
      if (ref.read(sessionProvider).asData?.value == null ||
          ref.read(memberProfileProvider).asData?.value?.id !=
              current.open.accountId ||
          !isValidPushLocation(current.open.location)) {
        return;
      }
      ref.read(liveRouterProvider).go(current.open.location);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = ref.watch(sessionProvider).asData?.value != null;
    final member = ref.watch(memberProfileProvider).asData?.value;
    final ready = signedIn && member != null;
    final push = ref.watch(pushRegistrationProvider);
    logMissingConfigOnce(
      ref.watch(configurationProvider),
      pushConfigured: push.device.configured,
    );
    if (push.device.configured) {
      final session = ref.watch(sessionProvider);
      if (session.hasValue && session.value == null) {
        push.bind(null);
      } else if (ready && !ref.watch(memberProfileProvider).isLoading) {
        push.bind((
          id: member.id,
          api: NotificationsApi(ref.watch(userClientProvider)),
        ));
      }
      ref.listen(pushOpenProvider, (_, next) {
        final opened = next.asData?.value;
        if (opened == null || !isValidPushLocation(opened.location)) return;
        _pendingPush = (open: opened, at: DateTime.now());
        _replayPendingPush(ref.read(memberProfileProvider).asData?.value?.id);
      });
      // Session/profile may become ready after the tap was queued.
      _replayPendingPush(ready ? member.id : null);
    }
    final prefs = ready
        ? ref.watch(accountPreferencesProvider).asData?.value
        : null;
    // Seed cold start (and the sign-in gate) with the last confirmed
    // appearance; server preferences replace it as soon as they load.
    final seed = ref.watch(appearanceSeedProvider);
    if (prefs != null) {
      final store = ref.read(localStoreProvider);
      final marker = '${prefs.theme.name}/${prefs.locale.languageCode}';
      if (_savedSeedMarker != marker) {
        _savedSeedMarker = marker;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          saveAppearanceSeed(store, prefs.theme, prefs.locale);
        });
      }
    }
    return MaterialApp.router(
      title: 'SadaFM',
      restorationScopeId: 'sadafm_app',
      debugShowCheckedModeBanner: false,
      theme: SadaTheme.light,
      darkTheme: SadaTheme.dark,
      highContrastTheme: SadaTheme.highContrastLight,
      highContrastDarkTheme: SadaTheme.highContrastDark,
      themeMode: prefs?.theme ?? seed?.theme ?? ThemeMode.light,
      locale: prefs?.locale ?? seed?.locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(liveRouterProvider),
    );
  }
}
