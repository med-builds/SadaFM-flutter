import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/http/dpop_interceptor.dart';
import '../../../core/routing/app_router.dart';

/// Native FCM/APNs push registration and deep-link router for SadaFM.
///
/// Mirrors `push-notifications.service.ts` and `notifications-api.ts`
/// (`POST/DELETE /v1/notifications/push-subscriptions`) with platform
/// discriminator (`ANDROID_FCM` | `IOS_APNS`).
final class PushNotificationsService {
  PushNotificationsService({
    required Dio dio,
    required GoRouter router,
    FirebaseMessaging? messaging,
  })  : _dio = dio,
        _router = router,
        _messaging = messaging ?? FirebaseMessaging.instance;

  final Dio _dio;
  final GoRouter _router;
  final FirebaseMessaging _messaging;

  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<RemoteMessage>? _openedAppSub;
  String? _registeredToken;

  String get _platform => Platform.isIOS ? 'IOS_APNS' : 'ANDROID_FCM';

  /// Wire once after login to handle cold-start and background notification taps.
  Future<void> attachDeepLinkHandlers() async {
    final initialMessage = await _messaging.getInitialMessage();
    if (initialMessage != null) {
      _routeFromPayload(initialMessage.data);
    }

    await _openedAppSub?.cancel();
    _openedAppSub = FirebaseMessaging.onMessageOpenedApp.listen((message) {
      _routeFromPayload(message.data);
    });

    await _tokenRefreshSub?.cancel();
    _tokenRefreshSub = _messaging.onTokenRefresh.listen((newToken) {
      unawaited(_registerToken(newToken));
    });
  }

  /// Request permission just-in-time (after joining a room or sending a DM—never on cold launch).
  Future<bool> requestPermissionAndRegister() async {
    final settings = await _messaging.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
    final granted =
        settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional;
    if (!granted) return false;

    final token = await _messaging.getToken();
    if (token == null || token.isEmpty) return false;
    await _registerToken(token);
    return true;
  }

  /// Must be called on logout before clearing Auth0 credentials.
  Future<void> unregisterCurrentToken() async {
    final token = _registeredToken ?? await _messaging.getToken();
    _registeredToken = null;
    if (token == null || token.isEmpty) return;

    try {
      await _dio.delete<void>(
        '/v1/notifications/push-subscriptions',
        data: {'token': token},
      );
    } catch (error) {
      // Best-effort cleanup on logout; never block session teardown.
      debugPrint('push_notifications_service.dart: $error');
    }
    await _messaging.deleteToken();
  }

  Future<void> _registerToken(String token) async {
    await _dio.post<void>(
      '/v1/notifications/push-subscriptions',
      data: {
        'token': token,
        'platform': _platform,
      },
    );
    _registeredToken = token;
  }

  /// Routes `MESSAGING_NOTICE` and room/social pushes directly into `go_router`.
  void _routeFromPayload(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    final conversationId = data['conversationId'] as String?;
    final roomId = data['roomId'] as String? ?? data['referenceId'] as String?;
    final actorId = data['actorId'] as String?;

    if (type == 'MESSAGING_NOTICE' &&
        conversationId != null &&
        conversationId.isNotEmpty) {
      _router.go('/chats/$conversationId');
      return;
    }

    switch (type) {
      case 'HOST_WENT_LIVE' || 'ROOM_DIRECT_INVITE' || 'COMMENT_MENTION' || 'COMMENT_REPLY'
          when roomId != null && roomId.isNotEmpty:
        _router.push('/room/$roomId');
      case 'NEW_FOLLOWER' when actorId != null && actorId.isNotEmpty:
        _router.go('/people/$actorId');
      default:
        _router.go('/notifications');
    }
  }

  void dispose() {
    unawaited(_tokenRefreshSub?.cancel());
    unawaited(_openedAppSub?.cancel());
  }
}

final pushNotificationsServiceProvider = Provider<PushNotificationsService>((ref) {
  final service = PushNotificationsService(
    dio: ref.watch(dioProvider),
    router: ref.watch(appRouterProvider),
  );
  ref.onDispose(service.dispose);
  return service;
});
