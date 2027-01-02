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

/// Atomic sign-in and sign-out coordinator preventing cross-account state/token leaks.
final class SessionCoordinator {
  SessionCoordinator(this._ref);

  final Ref _ref;

  /// Runs Auth0 PKCE + hardware DPoP login, then boots realtime SSE, push deep-links,
  /// and initial DM unread sync.
  Future<void> signIn() async {
    final userId = await _ref.read(dpopAuthServiceProvider).login();
    _ref.read(authSessionProvider.notifier).setAuthenticated(userId);

    unawaited(_ref.read(pushNotificationsServiceProvider).attachDeepLinkHandlers());
    _ref.read(notificationStreamClientProvider).start();
    unawaited(
      _ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread(),
    );
  }

  /// Executes teardown in strict dependency order while DPoP auth is still valid.
  Future<void> signOut() async {
    // 1. Unregister push token on backend before revoking credentials.
    await _ref.read(pushNotificationsServiceProvider).unregisterCurrentToken();

    // 2. Leave any active live voice room (offline-safe).
    final activeRoomId = _ref.read(activeRoomIdProvider);
    if (activeRoomId != null) {
      try {
        await _ref.read(roomsApiProvider).leaveRoom(activeRoomId);
      } catch (_) {
        // Best-effort server leave; always disconnect local audio below.
      }
      await _ref.read(liveKitRoomEngineProvider.notifier).leave();
    }
    _ref.read(liveRoomControllerProvider.notifier).reset();

    // 3. Tear down SSE and wipe user-scoped in-memory stores.
    _ref.read(notificationStreamClientProvider).resetForAccountChange();
    await _ref.read(dmVoiceRecorderProvider.notifier).cancel();
    await _ref.read(dmVoicePlayerProvider.notifier).stop();
    _ref.read(dmSyncControllerProvider.notifier).reset();

    // 4. Clear Auth0 credentials, hardware P-256 DPoP key, and secure storage.
    await _ref.read(dpopAuthServiceProvider).logout();
    _ref.read(authSessionProvider.notifier).clear();
  }
}

final sessionCoordinatorProvider = Provider<SessionCoordinator>((ref) {
  return SessionCoordinator(ref);
});
