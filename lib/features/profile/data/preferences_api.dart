import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/dpop_auth_service.dart';
import '../../../core/http/dpop_interceptor.dart';

enum AppThemePreference {
  system('SYSTEM', ThemeMode.system),
  light('LIGHT', ThemeMode.light),
  dark('DARK', ThemeMode.dark);

  const AppThemePreference(this.wireValue, this.themeMode);
  final String wireValue;
  final ThemeMode themeMode;

  static AppThemePreference fromWire(String? raw) => switch (raw) {
        'LIGHT' => AppThemePreference.light,
        'DARK' => AppThemePreference.dark,
        _ => AppThemePreference.system,
      };
}

enum RoomInvitePolicy {
  everyone('EVERYONE', 'Everyone'),
  following('FOLLOWING', 'Following'),
  nobody('NOBODY', 'Nobody');

  const RoomInvitePolicy(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static RoomInvitePolicy fromWire(String? raw) => switch (raw) {
        'FOLLOWING' => RoomInvitePolicy.following,
        'NOBODY' => RoomInvitePolicy.nobody,
        _ => RoomInvitePolicy.everyone,
      };
}

enum MessagingContactPolicy {
  allowRequests('ALLOW_REQUESTS', 'Requests'),
  mutuals('MUTUALS', 'Mutuals'),
  off('OFF', 'No one');

  const MessagingContactPolicy(this.wireValue, this.label);
  final String wireValue;
  final String label;

  static MessagingContactPolicy fromWire(String? raw) => switch (raw) {
        'MUTUALS' => MessagingContactPolicy.mutuals,
        'OFF' => MessagingContactPolicy.off,
        _ => MessagingContactPolicy.allowRequests,
      };
}

final class UserPreferences {
  const UserPreferences({
    this.theme = AppThemePreference.system,
    this.uiLanguage = 'en',
    this.hostWentLive = true,
    this.roomDirectInvite = true,
    this.commentMentions = true,
    this.newFollower = true,
    this.privateMessages = true,
    this.messageRequests = true,
    this.stageHandRaiseSound = true,
    this.stageHandRaiseVibration = false,
    this.allowRoomInvites = RoomInvitePolicy.everyone,
    this.showOnlineStatus = true,
    this.messagingContactPolicy = MessagingContactPolicy.allowRequests,
    this.showReadReceipts,
    this.personalizationEnabled = false,
  });

  factory UserPreferences.fromJson(Map<String, Object?> json) {
    final notif = (json['notifications'] as Map?)?.cast<String, Object?>() ?? const {};
    final priv = (json['privacy'] as Map?)?.cast<String, Object?>() ?? const {};
    final eng = (json['engagement'] as Map?)?.cast<String, Object?>() ?? const {};
    final rawReadReceipts = priv['showReadReceipts'];
    return UserPreferences(
      theme: AppThemePreference.fromWire(json['theme'] as String?),
      uiLanguage: (json['uiLanguage'] as String?) ?? 'en',
      hostWentLive: notif['hostWentLive'] != false,
      roomDirectInvite: notif['roomDirectInvite'] != false,
      commentMentions: notif['commentMentions'] != false,
      newFollower: notif['newFollower'] != false,
      privateMessages: notif['privateMessages'] != false,
      messageRequests: notif['messageRequests'] != false,
      stageHandRaiseSound: notif['stageHandRaiseSound'] != false,
      stageHandRaiseVibration: notif['stageHandRaiseVibration'] == true,
      allowRoomInvites:
          RoomInvitePolicy.fromWire(priv['allowRoomInvites'] as String?),
      showOnlineStatus: priv['showOnlineStatus'] != false,
      messagingContactPolicy: MessagingContactPolicy.fromWire(
        priv['messagingContactPolicy'] as String?,
      ),
      showReadReceipts: rawReadReceipts is bool ? rawReadReceipts : null,
      personalizationEnabled: eng['personalizationEnabled'] == true,
    );
  }

  final AppThemePreference theme;
  final String uiLanguage;
  final bool hostWentLive;
  final bool roomDirectInvite;
  final bool commentMentions;
  final bool newFollower;
  final bool privateMessages;
  final bool messageRequests;
  final bool stageHandRaiseSound;
  final bool stageHandRaiseVibration;
  final RoomInvitePolicy allowRoomInvites;
  final bool showOnlineStatus;
  final MessagingContactPolicy messagingContactPolicy;
  final bool? showReadReceipts;
  final bool personalizationEnabled;
}

/// 1:1 port of `src/app/core/preferences/preferences.store.ts` (`/v1/users/me/preferences`).
final class PreferencesApi {
  PreferencesApi({required Dio dio}) : _dio = dio;

  static const _path = '/v1/users/me/preferences';
  final Dio _dio;

  Future<UserPreferences> getPreferences({CancelToken? cancelToken}) async {
    final res = await _dio.get<Map<String, Object?>>(
      _path,
      cancelToken: cancelToken,
    );
    return UserPreferences.fromJson(res.data ?? const {});
  }

  Future<UserPreferences> patchPreferences(Map<String, Object?> patch) async {
    final res = await _dio.patch<Map<String, Object?>>(
      _path,
      data: patch,
    );
    return UserPreferences.fromJson(res.data ?? const {});
  }
}

final preferencesApiProvider = Provider<PreferencesApi>((ref) {
  return PreferencesApi(dio: ref.watch(dioProvider));
});

final userPreferencesProvider =
    AsyncNotifierProvider<UserPreferencesController, UserPreferences>(
  UserPreferencesController.new,
);

final class UserPreferencesController extends AsyncNotifier<UserPreferences> {
  @override
  Future<UserPreferences> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) {
      return const UserPreferences();
    }
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('preferences_disposed'));
    return ref
        .watch(preferencesApiProvider)
        .getPreferences(cancelToken: cancelToken);
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(preferencesApiProvider).getPreferences(),
    );
  }

  Future<void> patch(Map<String, Object?> delta) async {
    final updated = await ref.read(preferencesApiProvider).patchPreferences(delta);
    if (ref.mounted) state = AsyncData(updated);
  }
}

final appThemeModeProvider = Provider<ThemeMode>((ref) {
  final isAuthenticated =
      ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
  if (!isAuthenticated) return ThemeMode.system;
  final prefs = ref.watch(userPreferencesProvider).value;
  return prefs?.theme.themeMode ?? ThemeMode.system;
});

final class LocalLocaleOverrideNotifier extends Notifier<Locale?> {
  @override
  Locale? build() => null;

  void setLocale(Locale? locale) => state = locale;
}

final localLocaleOverrideProvider =
    NotifierProvider<LocalLocaleOverrideNotifier, Locale?>(
  LocalLocaleOverrideNotifier.new,
);

/// Resolves active app locale (`en`, `fr`, `ar`) from user preferences when signed in,
/// falling back to any unauthenticated local override or platform locale.
final appLocaleProvider = Provider<Locale?>((ref) {
  final override = ref.watch(localLocaleOverrideProvider);
  final isAuthenticated =
      ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
  if (!isAuthenticated) return override;
  final lang = ref.watch(userPreferencesProvider).value?.uiLanguage;
  if (lang != null && {'en', 'fr', 'ar'}.contains(lang)) {
    return Locale(lang);
  }
  return override;
});
