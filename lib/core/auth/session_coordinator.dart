import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/dm/presentation/providers/dm_sync_controller.dart';
import '../../features/dm/presentation/providers/dm_voice_player_controller.dart';
import '../../features/dm/presentation/providers/dm_voice_recorder_controller.dart';
import '../../features/notifications/data/push_notifications_service.dart';
import '../../features/room/data/livekit_room_engine.dart';
import '../../features/room/presentation/providers/live_room_controller.dart';
import '../../features/rooms/data/rooms_api.dart';
import '../realtime/notification_stream_client.dart';
import '../routing/app_router.dart';
import 'dpop_auth_service.dart';

final class SessionCoordinator {
  SessionCoordinator(this._ref);
  final Ref _ref;
  bool _endingSession = false;

  Future<void> restore() async {
    try {
      final userId = await _ref.read(dpopAuthServiceProvider).restore();
      if (userId == null) {
        _ref.read(authSessionProvider.notifier).clear();
        return;
      }
      _startSession(userId);
    } catch (_) {
      // Secure storage or network can fail at startup. Never show an
      // authenticated screen until credentials have been restored successfully.
      _ref.read(authSessionProvider.notifier).clear();
    }
  }

  Future<void> signIn({String? uiLocale}) async {
    final userId = await _ref
        .read(dpopAuthServiceProvider)
        .login(uiLocale: uiLocale);
    _startSession(userId);
  }

  void _startSession(String userId) {
    _ref.read(authSessionProvider.notifier).setAuthenticated(userId);
    _ref.read(notificationStreamClientProvider).start();
    unawaited(
      _bestEffort(
        () => _ref
            .read(pushNotificationsServiceProvider)
            .attachDeepLinkHandlers(),
      ),
    );
    unawaited(
      _bestEffort(
        () => _ref
            .read(dmSyncControllerProvider.notifier)
            .syncActiveThreadAndUnread(),
      ),
    );
  }

  Future<void> signOut() async {
    if (_endingSession) return;
    _endingSession = true;
    try {
      await _bestEffort(
        () => _ref
            .read(pushNotificationsServiceProvider)
            .unregisterCurrentToken(),
      );
      final activeRoomId = _ref.read(activeRoomIdProvider);
      if (activeRoomId != null) {
        await _bestEffort(
          () => _ref.read(roomsApiProvider).leaveRoom(activeRoomId),
        );
      }
      try {
        await _stopLocalSession();
      } finally {
        await _ref.read(dpopAuthServiceProvider).logout();
      }
    } finally {
      _ref.read(authSessionProvider.notifier).clear();
      _endingSession = false;
    }
  }

  /// A terminal 401 must not strand the app on protected pages or invalidate
  /// a later account. No more server requests using rejected credentials.
  Future<void> expireSession(String account) async {
    if (_endingSession || _ref.read(authSessionProvider).userId != account)
      return;
    _endingSession = true;
    try {
      try {
        await _stopLocalSession();
      } finally {
        await _bestEffort(
          () => _ref.read(dpopAuthServiceProvider).clearLocalSession(),
        );
      }
    } finally {
      _ref.read(authSessionProvider.notifier).clear();
      _endingSession = false;
    }
  }

  Future<void> _stopLocalSession() async {
    _ref.read(notificationStreamClientProvider).resetForAccountChange();
    _ref.invalidate(pushNotificationsServiceProvider);
    await _bestEffort(
      () => _ref.read(liveKitRoomEngineProvider.notifier).leave(),
    );
    _ref.read(liveRoomControllerProvider.notifier).reset();
    _ref.read(activeRoomIdProvider.notifier).setRoomId(null);
    await _bestEffort(
      () => _ref.read(dmVoiceRecorderProvider.notifier).cancel(),
    );
    await _bestEffort(() => _ref.read(dmVoicePlayerProvider.notifier).stop());
    _ref.read(dmSyncControllerProvider.notifier).reset();
  }

  Future<void> _bestEffort(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      /* Local teardown must continue. */
    }
  }
}

final sessionCoordinatorProvider = Provider<SessionCoordinator>(
  SessionCoordinator.new,
);
