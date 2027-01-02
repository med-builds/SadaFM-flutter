import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/lifecycle/app_lifecycle_coordinator.dart';
import 'core/auth/dpop_auth_service.dart';
import 'core/auth/session_coordinator.dart';
import 'core/routing/app_router.dart';
import 'core/theme/sada_theme.dart';
import 'features/profile/data/preferences_api.dart';
import 'features/room/data/livekit_room_engine.dart';
import 'features/room/data/pigeon_room_audio_controller.dart';
import 'features/rooms/data/rooms_api.dart';
import 'l10n/app_localizations.dart';

final class SadaFmApp extends ConsumerStatefulWidget {
  const SadaFmApp({super.key});

  @override
  ConsumerState<SadaFmApp> createState() => _SadaFmAppState();
}

final class _SadaFmAppState extends ConsumerState<SadaFmApp> {
  @override
  void initState() {
    super.initState();
    unawaited(
      Future.microtask(() => ref.read(sessionCoordinatorProvider).restore()),
    );
    // Bind OS lock-screen / CallKit / Android notification callbacks once at startup.
    PigeonRoomAudioCallbacks.bind(
      onMuteToggled: (isMuted) =>
          ref.read(liveKitRoomEngineProvider.notifier).setMuted(isMuted),
      onLeaveRequested: () async {
        final roomId = ref.read(activeRoomIdProvider);
        if (roomId != null) {
          try {
            await ref.read(roomsApiProvider).leaveRoom(roomId);
          } catch (e) {
            debugPrint('Leave room failed during OS request: $e');
          }
        }
        await ref.read(liveKitRoomEngineProvider.notifier).leave();
      },
      onInterruptionChanged: (interrupted) => ref
          .read(liveKitRoomEngineProvider.notifier)
          .handleOsInterruption(interrupted),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(appLifecycleCoordinatorProvider);
    final restoring = ref.watch(
      authSessionProvider.select((state) => state.isRestoring),
    );
    final themeMode = ref.watch(appThemeModeProvider);
    final locale = ref.watch(appLocaleProvider);

    if (restoring) {
      return MaterialApp(
        title: 'SadaFM',
        theme: SadaTheme.light(),
        darkTheme: SadaTheme.dark(),
        themeMode: themeMode,
        locale: locale,
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }
    final router = ref.watch(appRouterProvider);
    return MaterialApp.router(
      title: 'SadaFM',
      theme: SadaTheme.light(),
      darkTheme: SadaTheme.dark(),
      themeMode: themeMode,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      routerConfig: router,
    );
  }
}
