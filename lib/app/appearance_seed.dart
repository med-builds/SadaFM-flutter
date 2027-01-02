import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/local_store.dart';

/// Last confirmed theme/locale, cached locally so a cold start (including the
/// sign-in gate, before account preferences load) opens in the appearance the
/// member last used instead of flashing light/English. The server preference
/// still wins as soon as it loads; this is only a seed.
typedef AppearanceSeed = ({ThemeMode theme, Locale locale});

const _key = 'appearance_seed_v1';
const _supportedLanguages = {'en', 'fr', 'ar'};

AppearanceSeed? readAppearanceSeed(LocalStore store) {
  try {
    final raw = store.readSync(_key);
    if (raw == null) return null;
    final data = jsonDecode(raw);
    if (data is! Map<String, dynamic>) return null;
    final theme = ThemeMode.values
        .where((value) => value.name == data['theme'])
        .firstOrNull;
    final language = data['locale'];
    if (theme == null ||
        language is! String ||
        !_supportedLanguages.contains(language)) {
      return null;
    }
    return (theme: theme, locale: Locale(language));
  } catch (_) {
    return null;
  }
}

Future<void> saveAppearanceSeed(
  LocalStore store,
  ThemeMode theme,
  Locale locale,
) {
  if (!_supportedLanguages.contains(locale.languageCode)) {
    return Future.value();
  }
  return store.write(
    _key,
    jsonEncode({'theme': theme.name, 'locale': locale.languageCode}),
  );
}

/// Read once per process; the file is tiny and a synchronous read is what
/// makes the seed apply to the very first frame. The pre-auth language
/// switcher updates it in place so the sign-in gate (and the Auth0 page,
/// via ui_locales) immediately uses the chosen language; a signed-in
/// member's server preference still wins once it loads.
final appearanceSeedProvider =
    NotifierProvider<AppearanceSeedNotifier, AppearanceSeed?>(
      AppearanceSeedNotifier.new,
    );

class AppearanceSeedNotifier extends Notifier<AppearanceSeed?> {
  @override
  AppearanceSeed? build() => readAppearanceSeed(ref.watch(localStoreProvider));

  void setLocale(Locale locale) {
    if (!_supportedLanguages.contains(locale.languageCode)) return;
    final theme = state?.theme ?? ThemeMode.light;
    state = (theme: theme, locale: locale);
    saveAppearanceSeed(ref.read(localStoreProvider), theme, locale);
  }
}
