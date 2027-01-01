import 'package:sadafm_mobile/features/notifications/data/notifications_api.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/push_registration.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';
import 'package:sadafm_mobile/app/live_router.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';

class SadaApp extends ConsumerWidget {
  const SadaApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(sessionProvider).asData?.value != null;
    final ready =
        signedIn && ref.watch(memberProfileProvider).asData?.value != null;
    final push = ref.watch(pushRegistrationProvider);
    if (push.device.configured) {
      final session = ref.watch(sessionProvider);
      if (session.hasValue && session.value == null) {
        push.bind(null);
      } else if (ready && !ref.watch(memberProfileProvider).isLoading) {
        final member = ref.watch(memberProfileProvider).requireValue!;
        push.bind((
          id: member.id,
          api: NotificationsApi(ref.watch(userClientProvider)),
        ));
      }
      ref.listen(pushOpenProvider, (_, next) {
        final opened = next.asData?.value;
        if (opened == null) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              ref.read(sessionProvider).asData?.value == null ||
              ref.read(memberProfileProvider).isLoading ||
              ref.read(memberProfileProvider).asData?.value?.id !=
                  opened.accountId) {
            return;
          }
          ref.read(liveRouterProvider).go(opened.location);
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      });
    }
    final prefs = ready
        ? ref.watch(accountPreferencesProvider).asData?.value
        : null;
    return MaterialApp.router(
      title: 'SadaFM',
      restorationScopeId: 'sadafm_app',
      debugShowCheckedModeBanner: false,
      theme: SadaTheme.light,
      darkTheme: SadaTheme.dark,
      highContrastTheme: SadaTheme.highContrastLight,
      highContrastDarkTheme: SadaTheme.highContrastDark,
      themeMode: prefs?.theme ?? ThemeMode.light,
      locale: prefs?.locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      routerConfig: ref.watch(liveRouterProvider),
    );
  }
}
