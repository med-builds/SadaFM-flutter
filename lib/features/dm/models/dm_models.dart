/// Exact Dart 3 models matching `src/app/features/dm/models/dm.models.ts`.

enum DmTab {
  primary('PRIMARY'),
  requests('REQUESTS'),
  archived('ARCHIVED');

  const DmTab(this.wireValue);
  final String wireValue;
}

enum DmState {
  active('ACTIVE'),
  pendingRequest('PENDING_REQUEST'),
  declined('DECLINED'),
  expired('EXPIRED');

  const DmState(this.wireValue);
  final String wireValue;

  static DmState parse(String? raw) => values.firstWhere(
        (e) => e.wireValue == raw,
        orElse: () => DmState.active,
      );
}

enum DmKind {
  text('TEXT'),
  correction('CORRECTION'),
  gif('GIF'),
  voiceNote('VOICE_NOTE'),
  roomInvite('ROOM_INVITE');

  const DmKind(this.wireValue);
  final String wireValue;

  static DmKind parse(String? raw) => values.firstWhere(
        (e) => e.wireValue == raw,
        orElse: () => DmKind.text,
      );
}

enum DmReportReason {
  spam('SPAM'),
  harassment('HARASSMENT'),
  unsafeContent('UNSAFE_CONTENT'),
  other('OTHER');

  const DmReportReason(this.wireValue);
  final String wireValue;
}

final class DmConversation {
  const DmConversation({
    required this.id,
    required this.peerId,
    required this.state,
    required this.incomingRequest,
    required this.lastMessageAt,
    required this.muted,
    required this.archived,
    required this.unreadCount,
    this.lastMessageKind,
    this.lastMessagePreview,
    this.mutedUntil,
    this.lastReadMessageId,
    this.requestExpiresAt,
  });

  factory DmConversation.fromJson(Map<String, Object?> json) => DmConversation(
        id: json['id'] as String,
        peerId: json['peerId'] as String,
        state: DmState.parse(json['state'] as String?),
        incomingRequest: json['incomingRequest'] == true,
        lastMessageKind: json['lastMessageKind'] is String
            ? DmKind.parse(json['lastMessageKind'] as String)
            : null,
        lastMessagePreview: json['lastMessagePreview'] as String?,
        lastMessageAt: json['lastMessageAt'] as String,
        muted: json['muted'] == true,
        mutedUntil: json['mutedUntil'] as String?,
        archived: json['archived'] == true,
        unreadCount: (json['unreadCount'] as num?)?.toInt() ?? 0,
        lastReadMessageId: json['lastReadMessageId'] as String?,
        requestExpiresAt: json['requestExpiresAt'] as String?,
      );

  final String id;
  final String peerId;
  final DmState state;
  final bool incomingRequest;
  final DmKind? lastMessageKind;
  final String? lastMessagePreview;
  final String lastMessageAt;
  final bool muted;
  final String? mutedUntil;
  final bool archived;
  final int unreadCount;
  final String? lastReadMessageId;
  final String? requestExpiresAt;
}

final class DmReaction {
  const DmReaction({required this.emoji, required this.userId});

  factory DmReaction.fromJson(Map<String, Object?> json) => DmReaction(
        emoji: json['emoji'] as String,
        userId: json['userId'] as String,
      );

  final String emoji;
  final String userId;
}

final class DmRoomInvitation {
  const DmRoomInvitation({
    required this.roomId,
    required this.title,
    required this.targetLanguage,
  });

  factory DmRoomInvitation.fromJson(Map<String, Object?> json) =>
      DmRoomInvitation(
        roomId: json['roomId'] as String,
        title: json['title'] as String,
        targetLanguage: json['targetLanguage'] as String,
      );

  final String roomId;
  final String title;
  final String targetLanguage;
}

final class DmMessage {
  const DmMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.clientMsgId,
    required this.kind,
    required this.hasVoiceNote,
    required this.deleted,
    required this.createdAt,
    required this.reactions,
    this.body,
    this.correctedBody,
    this.mediaUrl,
    this.voiceDurationMs,
    this.voiceCodec,
    this.voiceWaveform,
    this.editedAt,
    this.invitation,
  });

  factory DmMessage.fromJson(Map<String, Object?> json) {
    final rawReactions = (json['reactions'] as List?) ?? const [];
    final rawWave = json['voiceWaveform'] as List?;
    final rawInvite = json['invitation'];
    return DmMessage(
      id: json['id'] as String,
      conversationId: json['conversationId'] as String,
      senderId: json['senderId'] as String,
      clientMsgId: (json['clientMsgId'] as String?) ?? '',
      kind: DmKind.parse(json['kind'] as String?),
      body: json['body'] as String?,
      correctedBody: json['correctedBody'] as String?,
      mediaUrl: json['mediaUrl'] as String?,
      hasVoiceNote: json['hasVoiceNote'] == true,
      voiceDurationMs: (json['voiceDurationMs'] as num?)?.toInt(),
      voiceCodec: json['voiceCodec'] as String?,
      voiceWaveform: rawWave?.map((e) => (e as num).toDouble()).toList(),
      deleted: json['deleted'] == true,
      editedAt: json['editedAt'] as String?,
      createdAt: json['createdAt'] as String,
      reactions: rawReactions
          .whereType<Map>()
          .map((e) => DmReaction.fromJson(e.cast<String, Object?>()))
          .toList(),
      invitation: rawInvite is Map
          ? DmRoomInvitation.fromJson(rawInvite.cast<String, Object?>())
          : null,
    );
  }

  final String id;
  final String conversationId;
  final String senderId;
  final String clientMsgId;
  final DmKind kind;
  final String? body;
  final String? correctedBody;
  final String? mediaUrl;
  final bool hasVoiceNote;
  final int? voiceDurationMs;
  final String? voiceCodec;
  final List<double>? voiceWaveform;
  final bool deleted;
  final String? editedAt;
  final String createdAt;
  final List<DmReaction> reactions;
  final DmRoomInvitation? invitation;
}

final class DmPage<T> {
  const DmPage({
    required this.items,
    required this.hasMore,
    this.nextCursor,
    this.sequence,
  });

  final List<T> items;
  final bool hasMore;
  final String? nextCursor;
  final int? sequence;
}

/// Sealed outgoing message payload with client-generated `clientMsgId` for idempotent retries.
sealed class DmSend {
  const DmSend({required this.clientMsgId, this.replyToMessageId});

  final String clientMsgId;
  final String? replyToMessageId;

  Map<String, Object?> toJson();
}

final class DmSendText extends DmSend {
  const DmSendText({
    required super.clientMsgId,
    required this.body,
    super.replyToMessageId,
  });

  final String body;

  @override
  Map<String, Object?> toJson() => {
        'clientMsgId': clientMsgId,
        'kind': 'TEXT',
        'body': body,
        if (replyToMessageId != null) 'replyToMessageId': replyToMessageId,
      };
}

final class DmSendCorrection extends DmSend {
  const DmSendCorrection({
    required super.clientMsgId,
    required this.body,
    required this.correctedBody,
    super.replyToMessageId,
  });

  final String body;
  final String correctedBody;

  @override
  Map<String, Object?> toJson() => {
        'clientMsgId': clientMsgId,
        'kind': 'CORRECTION',
        'body': body,
        'correctedBody': correctedBody,
        if (replyToMessageId != null) 'replyToMessageId': replyToMessageId,
      };
}

final class DmSendGif extends DmSend {
  const DmSendGif({
    required super.clientMsgId,
    required this.mediaUrl,
    super.replyToMessageId,
  });

  final String mediaUrl;

  @override
  Map<String, Object?> toJson() => {
        'clientMsgId': clientMsgId,
        'kind': 'GIF',
        'mediaUrl': mediaUrl,
        if (replyToMessageId != null) 'replyToMessageId': replyToMessageId,
      };
}

final class DmSendVoiceNote extends DmSend {
  const DmSendVoiceNote({
    required super.clientMsgId,
    required this.mediaObjectKey,
    required this.voiceDurationMs,
    this.voiceCodec,
    this.voiceWaveform,
    super.replyToMessageId,
  });

  final String mediaObjectKey;
  final int voiceDurationMs;
  final String? voiceCodec;
  final List<double>? voiceWaveform;

  @override
  Map<String, Object?> toJson() => {
        'clientMsgId': clientMsgId,
        'kind': 'VOICE_NOTE',
        'mediaObjectKey': mediaObjectKey,
        'voiceDurationMs': voiceDurationMs,
        if (voiceCodec != null) 'voiceCodec': voiceCodec,
        if (voiceWaveform != null) 'voiceWaveform': voiceWaveform,
        if (replyToMessageId != null) 'replyToMessageId': replyToMessageId,
      };
}

final class DmThreadChange {
  const DmThreadChange({
    required this.sequence,
    required this.kind,
    this.messageId,
  });

  factory DmThreadChange.fromJson(Map<String, Object?> json) => DmThreadChange(
        sequence: (json['sequence'] as num).toInt(),
        kind: (json['kind'] as String?) ?? '',
        messageId: json['messageId'] as String?,
      );

  final int sequence;
  final String kind;
  final String? messageId;
}

final class DmThreadChanges {
  const DmThreadChanges({
    required this.items,
    required this.updates,
    required this.nextSequence,
    required this.hasMore,
    required this.resetRequired,
  });

  factory DmThreadChanges.fromJson(Map<String, Object?> json) => DmThreadChanges(
        items: ((json['items'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => DmThreadChange.fromJson(e.cast<String, Object?>()))
            .toList(),
        updates: ((json['updates'] as List?) ?? const [])
            .whereType<Map>()
            .map((e) => DmMessage.fromJson(e.cast<String, Object?>()))
            .toList(),
        nextSequence: (json['nextSequence'] as num?)?.toInt() ?? 0,
        hasMore: json['hasMore'] == true,
        resetRequired: json['resetRequired'] == true,
      );

  final List<DmThreadChange> items;
  final List<DmMessage> updates;
  final int nextSequence;
  final bool hasMore;
  final bool resetRequired;
}

final class DmVoiceUploadGrant {
  const DmVoiceUploadGrant({
    required this.conversationId,
    required this.mediaObjectKey,
    required this.uploadUrl,
    required this.expiresAt,
  });

  factory DmVoiceUploadGrant.fromJson(Map<String, Object?> json) =>
      DmVoiceUploadGrant(
        conversationId: json['conversationId'] as String,
        mediaObjectKey: json['mediaObjectKey'] as String,
        uploadUrl: json['uploadUrl'] as String,
        expiresAt: json['expiresAt'] as String,
      );

  final String conversationId;
  final String mediaObjectKey;
  final String uploadUrl;
  final String expiresAt;
}

final class DmVoicePlaybackGrant {
  const DmVoicePlaybackGrant({
    required this.messageId,
    required this.playbackUrl,
    required this.expiresAt,
  });

  factory DmVoicePlaybackGrant.fromJson(Map<String, Object?> json) =>
      DmVoicePlaybackGrant(
        messageId: json['messageId'] as String,
        playbackUrl: json['playbackUrl'] as String,
        expiresAt: json['expiresAt'] as String,
      );

  final String messageId;
  final String playbackUrl;
  final String expiresAt;
}
