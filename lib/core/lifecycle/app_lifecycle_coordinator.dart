import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/dm/presentation/providers/dm_sync_controller.dart';
import '../auth/dpop_auth_service.dart';
import '../realtime/notification_stream_client.dart';

/// Coordinates mobile OS lifecycle transitions (`AppLifecycleListener`) with
/// SSE pause/resume and DM delta-sync catch-up.
final class AppLifecycleCoordinator {
  AppLifecycleCoordinator({
    required Ref ref,
    required void Function() onResumeDeltaSync,
  })  : _ref = ref,
        _onResumeDeltaSync = onResumeDeltaSync {
    _listener = AppLifecycleListener(
      onResume: _handleResume,
      onHide: _handleBackground,
      onPause: _handleBackground,
      onDetach: _handleBackground,
    );
  }

  static const _resumeCatchupThreshold = Duration(seconds: 3);

  final Ref _ref;
  final void Function() _onResumeDeltaSync;
  late final AppLifecycleListener _listener;
  DateTime? _backgroundedAt;

  void _handleBackground() {
    _backgroundedAt ??= DateTime.now();
    _ref.read(notificationStreamClientProvider).pause();
  }

  void _handleResume() {
    final session = _ref.read(authSessionProvider);
    if (!session.isAuthenticated) return;

    _ref.read(notificationStreamClientProvider).start();

    final awayFor = _backgroundedAt == null
        ? Duration.zero
        : DateTime.now().difference(_backgroundedAt!);
    _backgroundedAt = null;

    if (awayFor >= _resumeCatchupThreshold) {
      _onResumeDeltaSync();
    }
  }

  void dispose() => _listener.dispose();
}

/// Triggers DM delta-sync and unread catch-up whenever the app returns from background.
final onResumeDeltaSyncProvider = Provider<void Function()>((ref) {
  return () {
    unawaited(
      ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread(),
    );
  };
});

final appLifecycleCoordinatorProvider = Provider<AppLifecycleCoordinator>((ref) {
  final coordinator = AppLifecycleCoordinator(
    ref: ref,
    onResumeDeltaSync: ref.watch(onResumeDeltaSyncProvider),
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
