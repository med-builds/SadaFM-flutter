/// Exact Dart 3 models matching `src/app/shared/models/voice-room.model.ts`.

enum BackendReaction {
  thumbsUp('THUMBS_UP', '👍', 'Thumbs up'),
  heart('HEART', '❤️', 'Heart'),
  laugh('LAUGH', '😂', 'Laughter'),
  clap('CLAP', '👏', 'Applause'),
  fire('FIRE', '🔥', 'Fire'),
  party('PARTY', '🎉', 'Celebration'),
  smile('SMILE', '😊', 'Smile'),
  sparkles('SPARKLES', '✨', 'Sparkles'),
  wow('WOW', '😮', 'Wow'),
  thanks('THANKS', '🙏', 'Thanks');

  const BackendReaction(this.code, this.emoji, this.label);

  final String code;
  final String emoji;
  final String label;
}

final class RoomSpeakerSummary {
  const RoomSpeakerSummary({
    required this.id,
    this.username,
    this.displayName,
    this.avatarUrl,
    this.countryCode,
    this.nativeLanguage,
  });

  factory RoomSpeakerSummary.fromJson(Map<String, Object?> json) =>
      RoomSpeakerSummary(
        id: (json['id'] as String?) ?? '',
        username: json['username'] as String?,
        displayName: json['displayName'] as String?,
        avatarUrl: json['avatarUrl'] as String?,
        countryCode: json['countryCode'] as String?,
        nativeLanguage: json['nativeLanguage'] as String?,
      );

  final String id;
  final String? username;
  final String? displayName;
  final String? avatarUrl;
  final String? countryCode;
  final String? nativeLanguage;

  String get label => (displayName?.trim().isNotEmpty == true)
      ? displayName!.trim()
      : (username ?? 'Speaker');
}

final class VoiceRoomDto {
  const VoiceRoomDto({
    required this.id,
    required this.title,
    required this.hostId,
    required this.targetLanguage,
    required this.nativeLanguage,
    required this.maxStageSeats,
    required this.speakers,
    required this.participantCount,
    required this.handRaiseCount,
    this.topic,
    this.createdAt,
    this.speakerSummaries = const [],
  });

  factory VoiceRoomDto.fromJson(Map<String, Object?> json) {
    final rawSpeakers = (json['speakers'] as List?) ?? const [];
    final rawSummaries = (json['speakerProfiles'] as List?) ?? const [];
    return VoiceRoomDto(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Live room',
      topic: json['topic'] as String?,
      hostId: (json['hostId'] as String?) ?? '',
      targetLanguage: (json['targetLanguage'] as String?) ?? '',
      nativeLanguage: (json['nativeLanguage'] as String?) ?? '',
      maxStageSeats: (json['maxStageSeats'] as num?)?.toInt() ?? 8,
      speakers: rawSpeakers.whereType<String>().toList(),
      participantCount: (json['participantCount'] as num?)?.toInt() ?? 0,
      handRaiseCount: (json['handRaiseCount'] as num?)?.toInt() ?? 0,
      createdAt: json['createdAt'] as String?,
      speakerSummaries: rawSummaries
          .whereType<Map>()
          .map((e) => RoomSpeakerSummary.fromJson(e.cast<String, Object?>()))
          .toList(),
    );
  }

  final String id;
  final String title;
  final String? topic;
  final String hostId;
  final String targetLanguage;
  final String nativeLanguage;
  final int maxStageSeats;
  final List<String> speakers;
  final int participantCount;
  final int handRaiseCount;
  final String? createdAt;
  final List<RoomSpeakerSummary> speakerSummaries;
}

final class RoomSessionDto {
  const RoomSessionDto({
    required this.roomId,
    required this.mediaUrl,
    required this.mediaToken,
    required this.role,
    required this.canPublishAudio,
    this.roomTitle,
    this.isModerator = false,
    this.isChatMuted = false,
    this.isSelfMuted = true,
    this.isMutedByHost = false,
  });

  factory RoomSessionDto.fromJson(Map<String, Object?> json) {
    final room = json['room'];
    final roomMap = room is Map ? room.cast<String, Object?>() : null;
    return RoomSessionDto(
      roomId: (roomMap?['id'] as String?) ?? (json['roomId'] as String?) ?? '',
      roomTitle: (roomMap?['title'] as String?) ?? (json['title'] as String?),
      mediaUrl: (json['mediaUrl'] as String?) ?? '',
      mediaToken: (json['mediaToken'] as String?) ?? '',
      role: (json['role'] as String?) ?? 'LISTENER',
      canPublishAudio: json['canPublishAudio'] == true,
      isModerator: json['isModerator'] == true,
      isChatMuted: json['isChatMuted'] == true,
      isSelfMuted: json['isSelfMuted'] != false,
      isMutedByHost: json['isMutedByHost'] == true,
    );
  }

  final String roomId;
  final String? roomTitle;
  final String mediaUrl;
  final String mediaToken;
  final String role;
  final bool canPublishAudio;
  final bool isModerator;
  final bool isChatMuted;
  final bool isSelfMuted;
  final bool isMutedByHost;
}
