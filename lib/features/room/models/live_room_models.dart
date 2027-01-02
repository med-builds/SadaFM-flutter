import '../../rooms/models/voice_room_models.dart';

final class RoomParticipant {
  const RoomParticipant({
    required this.userId,
    required this.displayName,
    this.username,
    this.avatarUrl,
    this.nativeLanguage,
    this.isReconnecting = false,
  });

  factory RoomParticipant.fromJson(Map<String, Object?> json) => RoomParticipant(
        userId: (json['userId'] as String?) ?? (json['id'] as String?) ?? '',
        displayName: (json['displayName'] as String?) ??
            (json['username'] as String?) ??
            'Member',
        username: json['username'] as String?,
        avatarUrl: json['avatarUrl'] as String?,
        nativeLanguage: json['nativeLanguage'] as String?,
        isReconnecting: json['isReconnecting'] == true,
      );

  final String userId;
  final String displayName;
  final String? username;
  final String? avatarUrl;
  final String? nativeLanguage;
  final bool isReconnecting;

  String get label => displayName.trim().isNotEmpty
      ? displayName.trim()
      : (username ?? 'Member');
}

final class AudiencePageResult {
  const AudiencePageResult({
    this.audiencePreview = const [],
    this.hasMoreAudience = false,
    this.nextCursor,
  });

  factory AudiencePageResult.fromJson(Map<String, Object?> json) {
    final raw = (json['audiencePreview'] as List?) ??
        (json['items'] as List?) ??
        (json['content'] as List?) ??
        const [];
    return AudiencePageResult(
      audiencePreview: raw
          .whereType<Map>()
          .map((e) => RoomParticipant.fromJson(e.cast<String, Object?>()))
          .toList(),
      hasMoreAudience: json['hasMoreAudience'] == true,
      nextCursor: json['nextCursor'] as String?,
    );
  }

  final List<RoomParticipant> audiencePreview;
  final bool hasMoreAudience;
  final String? nextCursor;
}

final class CommentReactionTally {
  const CommentReactionTally({
    this.counts = const {},
    this.mine,
  });

  factory CommentReactionTally.fromJson(Map<String, Object?> json) {
    final rawCounts = json['counts'];
    final parsed = <String, int>{};
    if (rawCounts is Map) {
      for (final entry in rawCounts.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is num && value > 0) {
          parsed[key] = value.toInt();
        }
      }
    }
    return CommentReactionTally(
      counts: parsed,
      mine: json['mine'] as String?,
    );
  }

  final Map<String, int> counts;
  final String? mine;
}

final class RoomComment {
  const RoomComment({
    required this.id,
    required this.authorId,
    required this.type,
    required this.content,
    required this.createdAt,
    this.correctedContent,
    this.pinnedAt,
    this.replyTo,
  });

  factory RoomComment.fromJson(Map<String, Object?> json) => RoomComment(
        id: (json['id'] as String?) ?? '',
        authorId: (json['authorId'] as String?) ?? '',
        type: (json['type'] as String?) ?? 'TEXT',
        content: (json['content'] as String?) ?? '',
        correctedContent: json['correctedContent'] as String?,
        pinnedAt: json['pinnedAt'] as String?,
        replyTo: json['replyTo'] as String?,
        createdAt: (json['createdAt'] as String?) ?? '',
      );

  final String id;
  final String authorId;
  final String type;
  final String content;
  final String? correctedContent;
  final String? pinnedAt;
  final String? replyTo;
  final String createdAt;

  bool get isPinned => pinnedAt != null && pinnedAt!.isNotEmpty;
}

final class RoomPoll {
  const RoomPoll({
    required this.id,
    required this.question,
    required this.optionA,
    required this.optionB,
    required this.status,
    this.countA = 0,
    this.countB = 0,
    this.resultsHidden = false,
  });

  factory RoomPoll.fromJson(Map<String, Object?> json) => RoomPoll(
        id: (json['id'] as String?) ?? '',
        question: (json['question'] as String?) ?? '',
        optionA: (json['optionA'] as String?) ?? 'Option A',
        optionB: (json['optionB'] as String?) ?? 'Option B',
        status: (json['status'] as String?) ?? 'OPEN',
        countA: (json['countA'] as num?)?.toInt() ?? 0,
        countB: (json['countB'] as num?)?.toInt() ?? 0,
        resultsHidden: json['resultsHidden'] == true,
      );

  final String id;
  final String question;
  final String optionA;
  final String optionB;
  final String status;
  final int countA;
  final int countB;
  final bool resultsHidden;

  bool get isOpen => status == 'OPEN';
  int get totalVotes => countA + countB;
}

final class RoomActivity {
  const RoomActivity({
    required this.id,
    required this.type,
    this.prompt,
    this.categoryLabel,
    this.wordMask,
    this.options = const [],
    this.statements = const [],
    this.revealed = false,
    this.answerIndex,
    this.answerText,
    this.explanation,
    this.storyLines = const [],
    this.isWordChain = false,
  });

  factory RoomActivity.fromJson(Map<String, Object?> json) {
    final opts = json['options'];
    final stmts = json['statements'];
    final storyRaw = json['lines'] ?? json['storyLines'];
    final answerIndex = (json['answerIndex'] as num?)?.toInt() ??
        (json['oddIndex'] as num?)?.toInt();
    final answerText = json['answerText'] as String?;
    final isRevealed = json['revealed'] == true ||
        answerIndex != null ||
        (answerText != null && answerText.isNotEmpty) ||
        json['roundSummary'] != null;

    return RoomActivity(
      id: (json['id'] as String?) ?? '',
      type: (json['type'] as String?) ?? 'HOT_SEAT',
      prompt: (json['prompt'] as String?) ?? (json['stem'] as String?),
      categoryLabel: json['categoryLabel'] as String?,
      wordMask: json['wordMask'] as String?,
      options: opts is List ? opts.whereType<String>().toList() : const [],
      statements: stmts is List ? stmts.whereType<String>().toList() : const [],
      revealed: isRevealed,
      answerIndex: answerIndex,
      answerText: answerText,
      explanation: (json['explanation'] as String?) ??
          (json['oddExplanation'] as String?),
      storyLines: storyRaw is List
          ? storyRaw
              .map((e) {
                if (e is String) return e;
                if (e is Map) return (e['text'] as String?) ?? '';
                return '';
              })
              .where((s) => s.isNotEmpty)
              .toList()
          : const [],
      isWordChain: json['wordChain'] is Map ||
          json['chainActive'] == true ||
          (json['totalWords'] is num && (json['totalWords'] as num) > 1),
    );
  }

  final String id;
  final String type;
  final String? prompt;
  final String? categoryLabel;
  final String? wordMask;
  final List<String> options;
  final List<String> statements;
  final bool revealed;
  final int? answerIndex;
  final String? answerText;
  final String? explanation;
  final List<String> storyLines;
  final bool isWordChain;
}

final class RoomSnapshot {
  const RoomSnapshot({
    required this.room,
    required this.role,
    this.isModerator = false,
    this.speakers = const [],
    this.audience = const [],
    this.audienceCount = 0,
    this.hasMoreAudience = false,
    this.audienceCursor,
    this.handRaiseQueue = const [],
    this.handRaiseProfiles = const [],
    this.hostMuted = const {},
    this.moderators = const {},
    this.pendingInvites = const {},
    this.microMicEnabled = false,
    this.topic,
    this.chatMuted = false,
    this.chatMutedUsers = const {},
    this.comments = const [],
    this.commentReactions = const {},
    this.activeActivity,
    this.activePoll,
    this.myPollVote,
    this.myGuess,
  });

  factory RoomSnapshot.fromJson(Map<String, Object?> json) {
    final roomMap = (json['room'] as Map?)?.cast<String, Object?>() ?? const {};
    final snap = (json['snapshot'] as Map?)?.cast<String, Object?>() ?? const {};
    final speakersRaw = (snap['speakers'] as List?) ?? const [];
    final audienceMap = (snap['audience'] as Map?)?.cast<String, Object?>();
    final audienceRaw = (audienceMap?['audiencePreview'] as List?) ??
        (audienceMap?['items'] as List?) ??
        (audienceMap?['content'] as List?) ??
        const [];
    final handQueueRaw = (snap['handRaiseQueue'] as List?) ?? const [];
    final handProfilesRaw = (snap['handRaiseProfiles'] as List?) ?? const [];
    final hostMutedRaw = (snap['hostMuted'] as List?) ?? const [];
    final moderatorsRaw = (snap['moderators'] as List?) ?? const [];
    final pendingInvitesRaw = (snap['pendingInvites'] as List?) ?? const [];
    final chatMap = (snap['chat'] as Map?)?.cast<String, Object?>() ?? const {};
    final commentsRaw = (chatMap['comments'] as List?) ?? const [];
    final mutedUsersRaw = (chatMap['mutedUsers'] as List?) ?? const [];
    final reactionsRaw = (chatMap['reactions'] as List?) ?? const [];
    final parsedReactions = <String, CommentReactionTally>{};
    for (final entry in reactionsRaw.whereType<Map>()) {
      final map = entry.cast<String, Object?>();
      final cid = map['commentId'] as String?;
      if (cid != null && cid.isNotEmpty) {
        parsedReactions[cid] = CommentReactionTally.fromJson(map);
      }
    }
    final engMap = (snap['engagement'] as Map?)?.cast<String, Object?>();
    final activityRaw = engMap?['activity'];
    final pollRaw = engMap?['poll'];

    return RoomSnapshot(
      room: VoiceRoomDto.fromJson(roomMap),
      role: (json['role'] as String?) ?? 'LISTENER',
      isModerator: json['isModerator'] == true,
      speakers: speakersRaw
          .whereType<Map>()
          .map((e) => RoomParticipant.fromJson(e.cast<String, Object?>()))
          .toList(),
      audience: audienceRaw
          .whereType<Map>()
          .map((e) => RoomParticipant.fromJson(e.cast<String, Object?>()))
          .toList(),
      audienceCount:
          (snap['audienceCount'] as num?)?.toInt() ?? audienceRaw.length,
      hasMoreAudience: audienceMap?['hasMoreAudience'] == true,
      audienceCursor: audienceMap?['nextCursor'] as String?,
      handRaiseQueue: handQueueRaw.whereType<String>().toList(),
      handRaiseProfiles: handProfilesRaw
          .whereType<Map>()
          .map((e) => RoomParticipant.fromJson(e.cast<String, Object?>()))
          .toList(),
      hostMuted: hostMutedRaw.whereType<String>().toSet(),
      moderators: moderatorsRaw.whereType<String>().toSet(),
      pendingInvites: pendingInvitesRaw.whereType<String>().toSet(),
      microMicEnabled: snap['microMicEnabled'] == true,
      topic: chatMap['topic'] as String?,
      chatMuted: chatMap['muted'] == true,
      chatMutedUsers: mutedUsersRaw.whereType<String>().toSet(),
      comments: commentsRaw
          .whereType<Map>()
          .map((e) => RoomComment.fromJson(e.cast<String, Object?>()))
          .toList(),
      commentReactions: parsedReactions,
      activeActivity: activityRaw is Map
          ? RoomActivity.fromJson(activityRaw.cast<String, Object?>())
          : null,
      activePoll: pollRaw is Map
          ? RoomPoll.fromJson(pollRaw.cast<String, Object?>())
          : null,
      myPollVote: engMap?['myPollVote'] as String?,
      myGuess: (engMap?['myGuess'] as num?)?.toInt(),
    );
  }

  final VoiceRoomDto room;
  final String role;
  final bool isModerator;
  final List<RoomParticipant> speakers;
  final List<RoomParticipant> audience;
  final int audienceCount;
  final bool hasMoreAudience;
  final String? audienceCursor;
  final List<String> handRaiseQueue;
  final List<RoomParticipant> handRaiseProfiles;
  final Set<String> hostMuted;
  final Set<String> moderators;
  final Set<String> pendingInvites;
  final bool microMicEnabled;
  final String? topic;
  final bool chatMuted;
  final Set<String> chatMutedUsers;
  final List<RoomComment> comments;
  final Map<String, CommentReactionTally> commentReactions;
  final RoomActivity? activeActivity;
  final RoomPoll? activePoll;
  final String? myPollVote;
  final int? myGuess;

  RoomSnapshot copyWith({
    List<RoomParticipant>? audience,
    bool? hasMoreAudience,
    String? audienceCursor,
    bool clearAudienceCursor = false,
    List<RoomComment>? comments,
    Map<String, CommentReactionTally>? commentReactions,
    String? topic,
    bool clearTopic = false,
    bool? chatMuted,
    Set<String>? chatMutedUsers,
    Set<String>? pendingInvites,
    bool? microMicEnabled,
  }) {
    return RoomSnapshot(
      room: room,
      role: role,
      isModerator: isModerator,
      speakers: speakers,
      audience: audience ?? this.audience,
      audienceCount: audienceCount,
      hasMoreAudience: hasMoreAudience ?? this.hasMoreAudience,
      audienceCursor:
          clearAudienceCursor ? null : (audienceCursor ?? this.audienceCursor),
      handRaiseQueue: handRaiseQueue,
      handRaiseProfiles: handRaiseProfiles,
      hostMuted: hostMuted,
      moderators: moderators,
      pendingInvites: pendingInvites ?? this.pendingInvites,
      microMicEnabled: microMicEnabled ?? this.microMicEnabled,
      topic: clearTopic ? null : (topic ?? this.topic),
      chatMuted: chatMuted ?? this.chatMuted,
      chatMutedUsers: chatMutedUsers ?? this.chatMutedUsers,
      comments: comments ?? this.comments,
      commentReactions: commentReactions ?? this.commentReactions,
      activeActivity: activeActivity,
      activePoll: activePoll,
      myPollVote: myPollVote,
      myGuess: myGuess,
    );
  }
}
