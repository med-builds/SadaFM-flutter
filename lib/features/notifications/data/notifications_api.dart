import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/auth/dpop_auth_service.dart';
import '../../../core/http/dpop_interceptor.dart';

final class NotificationItem {
  const NotificationItem({
    required this.id,
    required this.actorId,
    required this.type,
    required this.read,
    required this.createdAt,
    this.actorName,
    this.referenceId,
    this.title,
    this.body,
  });

  factory NotificationItem.fromJson(Map<String, Object?> json) =>
      NotificationItem(
        id: json['id'] as String,
        actorId: (json['actorId'] as String?) ?? '',
        actorName: json['actorName'] as String?,
        type: (json['type'] as String?) ?? '',
        referenceId: json['referenceId'] as String?,
        title: json['title'] as String?,
        body: json['body'] as String?,
        read: json['read'] == true,
        createdAt: (json['createdAt'] as String?) ?? '',
      );

  final String id;
  final String actorId;
  final String? actorName;
  final String type;
  final String? referenceId;
  final String? title;
  final String? body;
  final bool read;
  final String createdAt;
}

/// 1:1 port of `src/app/features/notifications/data-access/notifications-api.ts`.
final class NotificationsApi {
  NotificationsApi({required Dio dio}) : _dio = dio;

  static const _base = '/v1/notifications';
  final Dio _dio;

  Future<List<NotificationItem>> listInbox({
    int size = 20,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      _base,
      queryParameters: {'size': size},
      cancelToken: cancelToken,
    );
    final content = (res.data?['content'] as List?) ?? const [];
    return content
        .whereType<Map>()
        .map((e) => NotificationItem.fromJson(e.cast<String, Object?>()))
        .toList();
  }

  Future<void> markRead(String id) async {
    await _dio.patch<void>('$_base/${Uri.encodeComponent(id)}/read', data: const {});
  }

  Future<void> deleteOne(String id) async {
    await _dio.delete<void>('$_base/${Uri.encodeComponent(id)}');
  }
}

final notificationsApiProvider = Provider<NotificationsApi>((ref) {
  return NotificationsApi(dio: ref.watch(dioProvider));
});

final notificationsInboxProvider =
    AsyncNotifierProvider<NotificationsInboxController, List<NotificationItem>>(
  NotificationsInboxController.new,
);

final class NotificationsInboxController
    extends AsyncNotifier<List<NotificationItem>> {
  @override
  Future<List<NotificationItem>> build() async {
    final isAuthenticated =
        ref.watch(authSessionProvider.select((s) => s.isAuthenticated));
    if (!isAuthenticated) return const [];
    final cancelToken = CancelToken();
    ref.onDispose(() => cancelToken.cancel('notifications_disposed'));
    return ref.watch(notificationsApiProvider).listInbox(cancelToken: cancelToken);
  }

  Future<void> refresh() async {
    if (!ref.read(authSessionProvider).isAuthenticated) return;
    if (!state.hasValue) state = const AsyncLoading();
    state = await AsyncValue.guard(
      () => ref.read(notificationsApiProvider).listInbox(),
    );
  }

  Future<void> markRead(String id) async {
    await ref.read(notificationsApiProvider).markRead(id);
    await refresh();
  }

  Future<void> markAllRead(List<String> ids) async {
    if (ids.isEmpty) return;
    final api = ref.read(notificationsApiProvider);
    await Future.wait(
      ids.map(
        (id) => api.markRead(id).catchError((Object e) {
          debugPrint('markAllRead item $id failed: $e');
        }),
      ),
    );
    await refresh();
  }

  Future<void> deleteOne(String id) async {
    await ref.read(notificationsApiProvider).deleteOne(id);
    await refresh();
  }
}
