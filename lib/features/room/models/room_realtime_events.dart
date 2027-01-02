/// Exact LiveKit data-channel topics from `src/app/features/room/constants/room.constants.ts`.
abstract final class RoomDataTopics {
  static const roomEvents = 'room-events';
  static const chatEvents = 'room-chat';
  static const defaultMaxStageSeats = 8;
  static const audienceInitialLimit = 20;
}

/// Tolerant Dart 3 sealed hierarchy for `room-events` (`RoomRealtimeEvent`).
/// Unknown future event types decode into `UnknownRoomEvent` and never throw.
sealed class RoomRealtimeEvent {
  const RoomRealtimeEvent({
    required this.type,
    required this.raw,
    this.roomId,
    this.targetUserId,
    this.timestamp,
  });

  final String type;
  final Map<String, Object?> raw;
  final String? roomId;
  final String? targetUserId;
  final String? timestamp;

  static const knownTypes = <String>{
    'STAGE_UPDATED',
    'ACTIVITY_UPDATED',
    'ACTIVITY_REVEALED',
    'ACTIVITY_CLEARED',
    'POLL_OPENED',
    'POLL_UPDATED',
    'POLL_CLOSED',
    'MIC_INVITE',
    'MIC_INVITE_DECLINED',
    'MICRO_MIC_UPDATED',
    'STAGE_INVITED',
    'STAGE_INVITE_DECLINED',
    'STAGE_INVITE_CANCELLED',
    'STAGE_INVITE_EXPIRED',
    'HAND_RAISED',
    'HAND_LOWERED',
    'HAND_RAISE_APPROVED',
    'SPEAKER_RECONNECTING',
    'SPEAKER_RECONNECTED',
    'SPEAKER_MUTED',
    'SPEAKER_UNMUTED',
    'PRESENCE_CHANGED',
    'ROOM_UPDATED',
    'REACTIONS',
    'PARTICIPANT_PROFILE_UPDATED',
    'COMMENT_PINNED',
    'COMMENT_UNPINNED',
    'HOST_RECONNECTING',
    'HOST_RECONNECTED',
    'HOST_TRANSFERRED',
    'ROOM_IDLE_WARNING',
    'MODERATOR_ASSIGNED',
    'MODERATOR_REVOKED',
    'ROOM_CLOSED_HOST_ABSENT',
  };

  factory RoomRealtimeEvent.fromJson(Map<String, Object?> json) {
    final type = (json['type'] as String?) ?? '';
    final roomId = json['roomId'] as String?;
    final targetUserId = json['targetUserId'] as String?;
    final timestamp = json['timestamp'] as String?;

    if (!knownTypes.contains(type)) {
      return UnknownRoomEvent(
        type: type,
        raw: json,
        roomId: roomId,
        targetUserId: targetUserId,
        timestamp: timestamp,
      );
    }

    return switch (type) {
      'ROOM_CLOSED_HOST_ABSENT' => RoomClosedHostAbsentEvent(
          raw: json,
          roomId: roomId,
          timestamp: timestamp,
        ),
      'STAGE_UPDATED' ||
      'SPEAKER_MUTED' ||
      'SPEAKER_UNMUTED' ||
      'SPEAKER_RECONNECTING' ||
      'SPEAKER_RECONNECTED' ||
      'HAND_RAISED' ||
      'HAND_LOWERED' ||
      'HAND_RAISE_APPROVED' =>
        StageRoomEvent(
          type: type,
          raw: json,
          roomId: roomId,
          targetUserId: targetUserId,
          timestamp: timestamp,
        ),
      'ACTIVITY_UPDATED' ||
      'ACTIVITY_REVEALED' ||
      'ACTIVITY_CLEARED' ||
      'POLL_OPENED' ||
      'POLL_UPDATED' ||
      'POLL_CLOSED' =>
        EngagementRoomEvent(
          type: type,
          raw: json,
          roomId: roomId,
          timestamp: timestamp,
        ),
      _ => KnownRoomEvent(
          type: type,
          raw: json,
          roomId: roomId,
          targetUserId: targetUserId,
          timestamp: timestamp,
        ),
    };
  }
}

final class StageRoomEvent extends RoomRealtimeEvent {
  const StageRoomEvent({
    required super.type,
    required super.raw,
    super.roomId,
    super.targetUserId,
    super.timestamp,
  });
}

final class EngagementRoomEvent extends RoomRealtimeEvent {
  const EngagementRoomEvent({
    required super.type,
    required super.raw,
    super.roomId,
    super.timestamp,
  });
}

final class RoomClosedHostAbsentEvent extends RoomRealtimeEvent {
  const RoomClosedHostAbsentEvent({
    required super.raw,
    super.roomId,
    super.timestamp,
  }) : super(type: 'ROOM_CLOSED_HOST_ABSENT');
}

final class KnownRoomEvent extends RoomRealtimeEvent {
  const KnownRoomEvent({
    required super.type,
    required super.raw,
    super.roomId,
    super.targetUserId,
    super.timestamp,
  });
}

final class UnknownRoomEvent extends RoomRealtimeEvent {
  const UnknownRoomEvent({
    required super.type,
    required super.raw,
    super.roomId,
    super.targetUserId,
    super.timestamp,
  });
}

/// Tolerant Dart 3 sealed hierarchy for `room-chat` (`ChatRealtimeEvent`).
sealed class ChatRealtimeEvent {
  const ChatRealtimeEvent({
    required this.type,
    required this.raw,
    this.roomId,
    this.commentId,
    this.timestamp,
  });

  final String type;
  final Map<String, Object?> raw;
  final String? roomId;
  final String? commentId;
  final String? timestamp;

  static const knownTypes = <String>{
    'COMMENT_POSTED',
    'COMMENT_DELETED',
    'COMMENT_REACTED',
    'COMMENT_PINNED',
    'COMMENT_UNPINNED',
    'CORRECTION_RESOLVED',
    'CHAT_MUTED',
    'CHAT_UNMUTED',
    'TOPIC_CHANGED',
  };

  factory ChatRealtimeEvent.fromJson(Map<String, Object?> json) {
    final type = (json['type'] as String?) ?? '';
    final roomId = json['roomId'] as String?;
    final commentId = json['commentId'] as String?;
    final timestamp = json['timestamp'] as String?;

    if (!knownTypes.contains(type)) {
      return UnknownChatEvent(
        type: type,
        raw: json,
        roomId: roomId,
        commentId: commentId,
        timestamp: timestamp,
      );
    }

    return KnownChatEvent(
      type: type,
      raw: json,
      roomId: roomId,
      commentId: commentId,
      timestamp: timestamp,
    );
  }
}

final class KnownChatEvent extends ChatRealtimeEvent {
  const KnownChatEvent({
    required super.type,
    required super.raw,
    super.roomId,
    super.commentId,
    super.timestamp,
  });
}

final class UnknownChatEvent extends ChatRealtimeEvent {
  const UnknownChatEvent({
    required super.type,
    required super.raw,
    super.roomId,
    super.commentId,
    super.timestamp,
  });
}
