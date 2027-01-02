/// Public, server-authored engagement summary; never exposes activity content.
class ListedRoomEngagement {
  const ListedRoomEngagement({
    required this.revision,
    required this.activity,
    required this.pollOpen,
    required this.pollEndsAtMillis,
  });

  static ListedRoomEngagement? tryParse(Object? json) {
    if (json is! Map<String, dynamic> || json['revision'] is! int) return null;
    return ListedRoomEngagement(
      revision: json['revision'] as int,
      activity: json['activity'] is String ? json['activity'] as String : null,
      pollOpen: json['pollOpen'] == true,
      pollEndsAtMillis: json['pollEndsAt'] is int
          ? json['pollEndsAt'] as int
          : null,
    );
  }

  final int revision;
  final String? activity;
  final bool pollOpen;
  final int? pollEndsAtMillis;

  bool hasOpenPoll(int nowMillis) =>
      pollOpen && (pollEndsAtMillis == null || pollEndsAtMillis! > nowMillis);
}

class RoomSpeakerPreview {
  const RoomSpeakerPreview(this.id, this.name, this.avatarUrl, {this.username});

  factory RoomSpeakerPreview.fromJson(Map<String, dynamic> data) =>
      RoomSpeakerPreview(
        data['userId'] as String,
        data['displayName'] as String?,
        data['avatarUrl'] as String?,
        username: data['username'] as String?,
      );

  final String id;
  final String? name;
  final String? avatarUrl;
  final String? username;

  Map<String, dynamic> toJson() => {
    'userId': id,
    'displayName': name,
    'avatarUrl': avatarUrl,
    'username': username,
  };
}

class ListedRoom {
  const ListedRoom(
    this.id,
    this.title,
    this.topic,
    this.language,
    this.host,
    this.count, [
    this.hostAvatarUrl,
    this.speakerProfiles = const [],
    this.hostId,
    this.engagement,
    this.handRaiseCount = 0,
    this.maxStageSeats,
  ]) : nativeLanguage = null;
  const ListedRoom._withNative(
    this.id,
    this.title,
    this.topic,
    this.language,
    this.host,
    this.count, [
    this.hostAvatarUrl,
    this.speakerProfiles = const [],
    this.hostId,
    this.engagement,
    this.handRaiseCount = 0,
    this.nativeLanguage,
    this.maxStageSeats,
  ]);
  factory ListedRoom.fromJson(Map<String, dynamic> data) =>
      ListedRoom._withNative(
        data['id'] as String,
        data['title'] as String,
        data['topic'] as String? ?? '',
        data['targetLanguage'] as String,
        data['host']?['displayName'] as String?,
        data['participantCount'] as int,
        data['host']?['avatarUrl'] as String?,
        (data['speakerProfiles'] as List? ?? const [])
            .cast<Map<String, dynamic>>()
            .map(RoomSpeakerPreview.fromJson)
            .toList(),
        data['hostId'] as String?,
        ListedRoomEngagement.tryParse(data['engagement']),
        data['handRaiseCount'] is int ? data['handRaiseCount'] as int : 0,
        data['nativeLanguage'] as String?,
        data['maxStageSeats'] is int ? data['maxStageSeats'] as int : null,
      );
  final String id, title, topic, language;
  final String? host;
  final String? hostAvatarUrl;
  final List<RoomSpeakerPreview> speakerProfiles;
  final String? hostId;
  final ListedRoomEngagement? engagement;
  final int count;
  final int handRaiseCount;
  final String? nativeLanguage;

  /// Stage capacity when the directory payload provides it; older payloads
  /// omit it, so seat copy must stay absent rather than guessed.
  final int? maxStageSeats;

  /// Open stage seats: capacity minus host and previewed speakers.
  /// Null when capacity is unknown.
  int? get seatsOpen {
    final capacity = maxStageSeats;
    if (capacity == null) return null;
    final speakers = speakerProfiles.where((s) => s.id != hostId).length;
    final occupied = speakers + (hostId == null ? 0 : 1);
    return capacity - occupied < 0 ? 0 : capacity - occupied;
  }

  ListedRoom withCount(int value) => _copy(count: value);

  /// Applies a ROOM_STATS live payload. Absent fields keep current values;
  /// a present (possibly empty) speakerProfiles list replaces the preview.
  ListedRoom withLiveStats({
    int? count,
    List<RoomSpeakerPreview>? speakerProfiles,
    int? handRaiseCount,
  }) => _copy(
    count: count,
    speakerProfiles: speakerProfiles,
    handRaiseCount: handRaiseCount,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'topic': topic,
    'targetLanguage': language,
    'nativeLanguage': nativeLanguage,
    'host': {'displayName': host, 'avatarUrl': hostAvatarUrl},
    'participantCount': count,
    'speakerProfiles': speakerProfiles.map((s) => s.toJson()).toList(),
    'hostId': hostId,
    'handRaiseCount': handRaiseCount,
    'maxStageSeats': maxStageSeats,
  };

  ListedRoom withEngagement(ListedRoomEngagement? summary) =>
      summary == null ||
          (engagement != null && summary.revision <= engagement!.revision)
      ? this
      : _copy(engagement: summary);

  ListedRoom _copy({
    int? count,
    ListedRoomEngagement? engagement,
    List<RoomSpeakerPreview>? speakerProfiles,
    int? handRaiseCount,
  }) => ListedRoom._withNative(
    id,
    title,
    topic,
    language,
    host,
    count ?? this.count,
    hostAvatarUrl,
    speakerProfiles ?? this.speakerProfiles,
    hostId,
    engagement ?? this.engagement,
    handRaiseCount ?? this.handRaiseCount,
    nativeLanguage,
    maxStageSeats,
  );
}

class RoomDirectoryPage {
  factory RoomDirectoryPage.fromJson(
    Map<String, dynamic> data, {
    int requestedSize = 20,
  }) {
    final rooms = (data['content'] as List)
        .cast<Map<String, dynamic>>()
        .map(ListedRoom.fromJson)
        .toList();
    final hasNext = data['hasNext'] as bool? ?? rooms.length == requestedSize;
    String? afterCreatedAt, afterId;
    final cursors = data['cursors'];
    if (hasNext && cursors is List && cursors.isNotEmpty) {
      final last = cursors.last;
      final elements = last is Map ? last['elements'] : null;
      if (elements is List &&
          elements.length >= 2 &&
          elements[0] is String &&
          DateTime.tryParse(elements[0] as String) != null &&
          elements[1] is String &&
          (elements[1] as String).trim().isNotEmpty) {
        afterCreatedAt = elements[0] as String;
        afterId = elements[1] as String;
      }
    }
    if (hasNext && (afterCreatedAt == null || afterId == null)) {
      throw const FormatException('Room page is missing its next cursor');
    }
    return RoomDirectoryPage._(rooms, hasNext, afterCreatedAt, afterId);
  }

  const RoomDirectoryPage._(
    this.rooms,
    this.hasNext,
    this.afterCreatedAt,
    this.afterId,
  );

  final List<ListedRoom> rooms;
  final bool hasNext;
  final String? afterCreatedAt, afterId;
}

class LiveDirectoryUpdate {
  const LiveDirectoryUpdate(
    this.rooms,
    this.closedRoomIds, {
    this.participantCounts = const {},
    this.speakerProfiles = const {},
    this.handRaiseCounts = const {},
    this.isSnapshot = false,
  });
  final bool isSnapshot;
  final List<ListedRoom> rooms;
  final Set<String> closedRoomIds;
  final Map<String, int> participantCounts;
  final Map<String, List<RoomSpeakerPreview>> speakerProfiles;
  final Map<String, int> handRaiseCounts;
}

class RoomDirectory {
  Map<String, ListedRoom>? _rooms;
  final Set<String> _closedRoomIds = {};
  final Map<String, int> _participantCounts = {};
  final Map<String, List<RoomSpeakerPreview>> _speakerProfiles = {};
  final Map<String, int> _handRaiseCounts = {};

  LiveDirectoryUpdate? apply(Map<String, dynamic> event) {
    switch (event['type']) {
      case 'SNAPSHOT':
        final list = (event['rooms'] as List).cast<Map<String, dynamic>>().map(
          ListedRoom.fromJson,
        );
        final previous = _rooms;
        _rooms = {
          for (final room in list)
            room.id: room.withEngagement(previous?[room.id]?.engagement),
        };
        _closedRoomIds.clear();
        _participantCounts.clear();
        _speakerProfiles.clear();
        _handRaiseCounts.clear();
      case 'ROOM_OPENED' || 'ROOM_UPDATED':
        final room = ListedRoom.fromJson(event['room'] as Map<String, dynamic>);
        _closedRoomIds.remove(room.id);
        _participantCounts.remove(room.id);
        _speakerProfiles.remove(room.id);
        _handRaiseCounts.remove(room.id);
        _rooms?[room.id] = room.withEngagement(_rooms?[room.id]?.engagement);
      case 'ROOM_CLOSED':
        final id = event['roomId'] as String;
        _closedRoomIds.add(id);
        _participantCounts.remove(id);
        _speakerProfiles.remove(id);
        _handRaiseCounts.remove(id);
        _rooms?.remove(id);
      case 'ROOM_ENGAGEMENT':
        final room = _rooms?[event['roomId']];
        final summary = ListedRoomEngagement.tryParse(event['engagement']);
        if (room == null || summary == null) return null;
        final updated = room.withEngagement(summary);
        if (identical(room, updated)) return null;
        _rooms![room.id] = updated;
      case 'ROOM_STATS':
        final id = event['roomId'] as String;
        final live = event['live'] as Map<String, dynamic>;
        final count = live['participantCount'] as int;
        _participantCounts[id] = count;
        final rawProfiles = live['speakerProfiles'];
        final profiles = rawProfiles is List
            ? rawProfiles
                  .whereType<Map<String, dynamic>>()
                  .where((row) => row['userId'] is String)
                  .map(RoomSpeakerPreview.fromJson)
                  .toList()
            : null;
        if (profiles != null) _speakerProfiles[id] = profiles;
        final handRaises = live['handRaiseCount'];
        if (handRaises is int && handRaises >= 0) {
          _handRaiseCounts[id] = handRaises;
        }
        final room = _rooms?[id];
        if (room != null) {
          _rooms![id] = room.withLiveStats(
            count: count,
            speakerProfiles: profiles,
            handRaiseCount: handRaises is int && handRaises >= 0
                ? handRaises
                : null,
          );
        }
      default:
        return null;
    }
    if (_rooms == null) throw const FormatException('Room snapshot missing');
    return LiveDirectoryUpdate(
      List.unmodifiable(_rooms!.values),
      Set.unmodifiable(_closedRoomIds),
      participantCounts: Map.unmodifiable(_participantCounts),
      speakerProfiles: Map.unmodifiable(_speakerProfiles),
      handRaiseCounts: Map.unmodifiable(_handRaiseCounts),
      isSnapshot: event['type'] == 'SNAPSHOT',
    );
  }
}

/// Client-side best-match score for Rooms ordering (no backend change).
///
/// Higher is better: followed host (+100) beats a learning-language match
/// (+60); open stage seats add up to +24 (unknown capacity is neutral, a
/// full stage adds nothing); a room with people to talk to adds activity
/// points capped so size alone cannot beat language/follow signals
/// (participants up to +20, previewed speakers up to +12, hand raises up
/// to +6, a live activity +8, an open poll +4). Ties keep feed order.
int roomBestMatchScore(
  ListedRoom room, {
  required Set<String> learningLanguages,
  required Set<String> followedHosts,
}) {
  var score = 0;
  if (followedHosts.contains(room.hostId)) score += 100;
  if (learningLanguages.contains(room.language)) score += 60;
  final seats = room.seatsOpen;
  if (seats != null) score += seats.clamp(0, 6) * 4;
  score += room.count.clamp(0, 10) * 2;
  score += room.speakerProfiles.length.clamp(0, 4) * 3;
  score += room.handRaiseCount.clamp(0, 3) * 2;
  if (room.engagement?.activity != null) score += 8;
  if (room.engagement?.pollOpen == true) score += 4;
  return score;
}
