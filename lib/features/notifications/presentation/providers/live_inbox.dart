import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/core/network/server_events.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/notifications/data/notifications_api.dart';
import 'package:sadafm_mobile/features/connections/presentation/providers/member_relationships.dart';

class InboxItem {
  InboxItem.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      createdAt = data['createdAt'] as String,
      title = data['title'] as String?,
      body = data['body'] as String?,
      actor = data['actorName'] as String?,
      actorId = data['actorId'] as String?,
      actorAvatarUrl = data['actorAvatar'] as String?,
      referenceId = data['referenceId'] as String?,
      type = data['type'] as String,
      read = data['read'] as bool;
  final String id, createdAt, type;
  final String? title, body, actor, actorId, actorAvatarUrl, referenceId;
  String? get destination {
    final (base, target) = switch (type) {
      'NEW_FOLLOWER' => ('people', actorId),
      'HOST_WENT_LIVE' ||
      'ROOM_DIRECT_INVITE' ||
      'COMMENT_MENTION' ||
      'COMMENT_REPLY' => ('room', referenceId),
      _ => ('', null),
    };
    if (target == null || target.isEmpty) return null;
    return '/$base/${Uri.encodeComponent(target)}';
  }

  final bool read;
}

typedef InboxCursor = ({String time, String id});

class InboxPage {
  const InboxPage(this.items, this.next, {this.client});

  final List<InboxItem> items;
  final InboxCursor? next;
  final ApiClient? client;
}

final inboxPageProvider = FutureProvider.autoDispose
    .family<InboxPage, InboxCursor?>((ref, cursor) async {
      final api = NotificationsApi(ref.watch(userClientProvider));
      final result =
          (await api.notifications(
                afterCreatedAt: cursor?.time,
                afterId: cursor?.id,
              )).data
              as Map<String, dynamic>;
      final items = (result['content'] as List)
          .cast<Map<String, dynamic>>()
          .map(InboxItem.fromJson)
          .toList();
      // The backend returns a Micronaut CursoredPage: content, pageable,
      // cursors (one per row, elements = [createdAt, id] in sort order) and
      // hasNext. The next page starts after the last row's cursor, matching
      // the room directory parsing in listed_room.dart.
      InboxCursor? next;
      if (result['hasNext'] == true) {
        final cursors = result['cursors'];
        final last = cursors is List && cursors.isNotEmpty
            ? cursors.last
            : null;
        final elements = last is Map ? last['elements'] : null;
        if (elements is List &&
            elements.length >= 2 &&
            elements[0] is String &&
            elements[1] is String) {
          next = (time: elements[0] as String, id: elements[1] as String);
        }
        if (next == null ||
            next == cursor ||
            next.id.trim().isEmpty ||
            DateTime.tryParse(next.time) == null ||
            items.isEmpty) {
          throw const FormatException('Invalid notification page cursor');
        }
      }
      return InboxPage(items, next, client: api.http);
    }, retry: (_, _) => null);

/// Bounded, read-only view of follower notices already represented in Alerts.
final unreadFollowerIdsProvider = Provider.autoDispose<Set<String>>((ref) {
  final state = ref.watch(inboxPageProvider(null));
  final page = state.isLoading || state.hasError ? null : state.asData?.value;
  return {
    for (final item in page?.items ?? const <InboxItem>[])
      if (!item.read && item.type == 'NEW_FOLLOWER')
        if (item.actorId case final id? when id.isNotEmpty) id,
  };
});

final unreadCountProvider = FutureProvider.autoDispose<int>((ref) async {
  final result = await NotificationsApi(ref.watch(userClientProvider))
      .unreadCount();
  final count = (result.data as Map<String, dynamic>)['count'];
  if (count is! int || count < 0) {
    throw const FormatException('Invalid unread notification count');
  }
  return count;
}, retry: (_, _) => null);

final liveInboxActionsProvider = Provider((ref) {
  return LiveInboxActions(NotificationsApi(ref.watch(userClientProvider)));
});

class LiveInboxActions {
  const LiveInboxActions(this._api);

  final NotificationsApi _api;

  Future<void> read(String notificationId) async {
    await _api.read(notificationId);
  }

  Future<void> readThrough(String id) async {
    await _api.readThrough(id);
  }

  Future<void> remove(String notificationId) async {
    await _api.removeNotification(notificationId);
  }

  Future<void> clearAll([
    NotificationFilter filter = NotificationFilter.all,
  ]) async {
    await _api.clearNotifications(filter);
  }
}

typedef InboxSignal = ({
  String? actorId,
  bool? following,
  bool? followsMe,
  bool refresh,
  ServerEvent? dmEvent,
  Object? refreshToken,
});

InboxSignal? inboxSignalFor(ServerEvent event) {
  if (event.name == 'connected') {
    return (
      actorId: null,
      following: null,
      followsMe: null,
      refresh: true,
      dmEvent: null,
      // Equal Riverpod values are suppressed; every delivery can need a fetch.
      refreshToken: Object(),
    );
  }
  if (event.name.startsWith('DM_')) {
    try {
      final data = jsonDecode(event.data);
      if (data is Map<String, dynamic> &&
          data['conversationId'] is String &&
          data['type'] == event.name) {
        return (
          actorId: null,
          following: null,
          followsMe: null,
          refresh: false,
          dmEvent: event,
          refreshToken: null,
        );
      }
    } on FormatException {
      // Ignore malformed transient events.
    }
    return null;
  }
  if (event.name == 'notification' && event.id != null) {
    return (
      actorId: null,
      following: null,
      followsMe: null,
      refresh: false,
      dmEvent: null,
      refreshToken: Object(),
    );
  }
  if (event.name != 'relationship') return null;
  try {
    final data = jsonDecode(event.data);
    if (data is Map<String, dynamic> &&
        data['userId'] is String &&
        data['following'] is bool &&
        data['followsMe'] is bool) {
      return (
        actorId: data['userId'] as String,
        following: data['following'] as bool,
        followsMe: data['followsMe'] as bool,
        refresh: false,
        dmEvent: null,
        refreshToken: null,
      );
    }
  } on FormatException {
    // A malformed event must not interrupt notifications.
  }
  return null;
}

final inboxEventsProvider = StreamProvider.autoDispose<InboxSignal>((
  ref,
) async* {
  final api = ref.watch(userClientProvider);
  final transport = http.Client();
  ref.onDispose(transport.close);
  // Unbounded jittered reconnection with Last-Event-ID resume lives in
  // reconnectingEvents; terminal failures (401/403/404) still surface here.
  await for (final event in reconnectingEvents(api, transport, [
    'notifications',
    'stream',
  ], emitConnected: true)) {
    final signal = inboxSignalFor(event);
    if (signal != null) yield signal;
  }
}, retry: (_, _) => null);

// Resolved on demand when a live-alert menu is opened, not for every inbox row.
final alertLiveMuteProvider = FutureProvider.autoDispose.family<bool, String>(
  (ref, id) =>
      ref.watch(memberRelationshipActionsProvider).liveNotificationsMuted(id),
  retry: (_, _) => null,
);
