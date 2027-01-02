import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/routing/app_router.dart';
import '../../../rooms/data/rooms_api.dart';
import '../../../rooms/models/voice_room_models.dart';
import '../../data/livekit_room_engine.dart';
import '../../models/live_room_models.dart';
import '../../models/room_realtime_events.dart';

final class FloatingReaction {
  const FloatingReaction({
    required this.id,
    required this.emoji,
    this.senderLabel,
  });

  final String id;
  final String emoji;
  final String? senderLabel;
}

final class LiveRoomUiState {
  const LiveRoomUiState({
    this.roomId,
    this.snapshot,
    this.loading = false,
    this.loadingMoreAudience = false,
    this.error,
    this.closedByHostAbsence = false,
    this.myPollChoice,
    this.myActivityChoice,
    this.wordGuessSubmitted = false,
    this.floatingReactions = const [],
  });

  final String? roomId;
  final RoomSnapshot? snapshot;
  final bool loading;
  final bool loadingMoreAudience;
  final String? error;
  final bool closedByHostAbsence;
  final String? myPollChoice;
  final int? myActivityChoice;
  final bool wordGuessSubmitted;
  final List<FloatingReaction> floatingReactions;

  bool get isHost => snapshot?.role == 'HOST';
  bool get canModerate => isHost || (snapshot?.isModerator ?? false);

  bool isHandRaised(String? userId) =>
      userId != null && (snapshot?.handRaiseQueue.contains(userId) ?? false);

  bool isOnStage(String? userId) =>
      userId != null &&
      (snapshot?.speakers.any((s) => s.userId == userId) ?? false);

  bool isInvitedToStage(String? userId) =>
      userId != null && (snapshot?.pendingInvites.contains(userId) ?? false);

  RoomParticipant? findParticipant(String userId) {
    final snap = snapshot;
    if (snap == null) return null;
    for (final s in snap.speakers) {
      if (s.userId == userId) return s;
    }
    for (final h in snap.handRaiseProfiles) {
      if (h.userId == userId) return h;
    }
    for (final a in snap.audience) {
      if (a.userId == userId) return a;
    }
    return null;
  }

  String authorLabel(String userId) =>
      findParticipant(userId)?.label ?? 'Member';

  LiveRoomUiState copyWith({
    String? roomId,
    RoomSnapshot? snapshot,
    bool? loading,
    bool? loadingMoreAudience,
    String? error,
    bool clearError = false,
    bool? closedByHostAbsence,
    String? myPollChoice,
    bool clearPollChoice = false,
    int? myActivityChoice,
    bool clearActivityChoice = false,
    bool? wordGuessSubmitted,
    List<FloatingReaction>? floatingReactions,
  }) {
    return LiveRoomUiState(
      roomId: roomId ?? this.roomId,
      snapshot: snapshot ?? this.snapshot,
      loading: loading ?? this.loading,
      loadingMoreAudience: loadingMoreAudience ?? this.loadingMoreAudience,
      error: clearError ? null : (error ?? this.error),
      closedByHostAbsence: closedByHostAbsence ?? this.closedByHostAbsence,
      myPollChoice:
          clearPollChoice ? null : (myPollChoice ?? this.myPollChoice),
      myActivityChoice: clearActivityChoice
          ? null
          : (myActivityChoice ?? this.myActivityChoice),
      wordGuessSubmitted: wordGuessSubmitted ?? this.wordGuessSubmitted,
      floatingReactions: floatingReactions ?? this.floatingReactions,
    );
  }
}

/// Manages live room snapshot, keepalive heartbeats, LiveKit data-channel events,
/// stage moderation/invites, audience pagination, chat extras, polls, and activities.
final class LiveRoomController extends Notifier<LiveRoomUiState> {
  StreamSubscription<RoomRealtimeEvent>? _roomEventsSub;
  StreamSubscription<ChatRealtimeEvent>? _chatEventsSub;
  Timer? _keepaliveTimer;
  Timer? _refreshDebounce;
  final Map<String, Timer> _reactionTimers = {};
  int _reactionSeq = 0;

  @override
  LiveRoomUiState build() {
    final engine = ref.read(liveKitRoomEngineProvider.notifier);
    _roomEventsSub = engine.roomEvents.listen(_onRoomEvent);
    _chatEventsSub = engine.chatEvents.listen(_onChatEvent);

    ref.listen<String?>(activeRoomIdProvider, (prev, next) {
      if (prev != null && next == null && state.roomId == prev) {
        if (!state.closedByHostAbsence) {
          reset();
        }
      }
    });

    ref.onDispose(() {
      unawaited(_roomEventsSub?.cancel());
      unawaited(_chatEventsSub?.cancel());
      _cancelTimers();
    });

    return const LiveRoomUiState();
  }

  void _cancelTimers() {
    _keepaliveTimer?.cancel();
    _keepaliveTimer = null;
    _refreshDebounce?.cancel();
    _refreshDebounce = null;
    for (final timer in _reactionTimers.values) {
      timer.cancel();
    }
    _reactionTimers.clear();
  }

  Future<void> load(String roomId, {bool silent = false}) async {
    final switchingRoom = state.roomId != roomId;
    if (switchingRoom) {
      _cancelTimers();
      state = LiveRoomUiState(roomId: roomId, loading: !silent);
    } else if (!silent) {
      state = state.copyWith(loading: true, clearError: true);
    }

    try {
      final snapshot = await ref.read(roomsApiProvider).getSnapshot(roomId);
      if (!ref.mounted || state.roomId != roomId) return;

      final prevPollId = state.snapshot?.activePoll?.id;
      final nextPollId = snapshot.activePoll?.id;
      final prevActId = state.snapshot?.activeActivity?.id;
      final nextActId = snapshot.activeActivity?.id;

      state = state.copyWith(
        snapshot: snapshot,
        loading: false,
        clearError: true,
        myPollChoice: snapshot.myPollVote ??
            (prevPollId != nextPollId ? null : state.myPollChoice),
        clearPollChoice:
            snapshot.myPollVote == null && prevPollId != nextPollId,
        myActivityChoice: snapshot.myGuess ??
            (prevActId != nextActId ? null : state.myActivityChoice),
        clearActivityChoice:
            snapshot.myGuess == null && prevActId != nextActId,
        wordGuessSubmitted:
            prevActId != nextActId ? false : state.wordGuessSubmitted,
      );

      final myUserId = ref.read(authSessionProvider).userId;
      final onStageNow = state.isOnStage(myUserId);
      final engineState = ref.read(liveKitRoomEngineProvider);
      if (engineState.connected &&
          engineState.roomId == roomId &&
          engineState.isOnStage != onStageNow) {
        unawaited(
          ref.read(liveKitRoomEngineProvider.notifier).setOnStage(onStageNow),
        );
      }

      _ensureKeepalive(roomId);
    } catch (error) {
      if (!ref.mounted || state.roomId != roomId) return;
      final failure = describeHttpFailure(error, "Couldn't load room details.");
      state = state.copyWith(
        loading: false,
        error: silent ? state.error : failure.message,
      );
    }
  }

  Future<void> loadMoreAudience() async {
    final roomId = state.roomId;
    final snap = state.snapshot;
    if (roomId == null ||
        snap == null ||
        !snap.hasMoreAudience ||
        state.loadingMoreAudience) {
      return;
    }

    state = state.copyWith(loadingMoreAudience: true);
    try {
      final page = await ref
          .read(roomsApiProvider)
          .getAudiencePage(roomId, cursor: snap.audienceCursor);
      if (!ref.mounted || state.roomId != roomId) return;
      final existingIds = snap.audience.map((p) => p.userId).toSet();
      final merged = [
        ...snap.audience,
        ...page.audiencePreview.where((p) => existingIds.add(p.userId)),
      ];
      state = state.copyWith(
        loadingMoreAudience: false,
        snapshot: snap.copyWith(
          audience: merged,
          hasMoreAudience: page.hasMoreAudience,
          audienceCursor: page.nextCursor,
          clearAudienceCursor: page.nextCursor == null,
        ),
      );
    } catch (_) {
      if (!ref.mounted || state.roomId != roomId) return;
      state = state.copyWith(loadingMoreAudience: false);
    }
  }

  void _ensureKeepalive(String roomId) {
    if (_keepaliveTimer != null) return;
    _keepaliveTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      final currentRoomId = state.roomId;
      if (!ref.mounted || currentRoomId != roomId) return;
      unawaited(
        ref.read(roomsApiProvider).sendKeepalive(roomId).catchError((_) {}),
      );
    });
  }

  void _scheduleSilentRefresh() {
    final roomId = state.roomId;
    if (roomId == null) return;
    _refreshDebounce?.cancel();
    _refreshDebounce = Timer(const Duration(milliseconds: 250), () {
      if (ref.mounted && state.roomId == roomId) {
        unawaited(load(roomId, silent: true));
      }
    });
  }

  void _onRoomEvent(RoomRealtimeEvent event) {
    final roomId = state.roomId;
    if (roomId == null) return;
    if (event.roomId != null && event.roomId != roomId) return;

    switch (event) {
      case RoomClosedHostAbsentEvent():
        _cancelTimers();
        state = state.copyWith(closedByHostAbsence: true);
        unawaited(ref.read(liveKitRoomEngineProvider.notifier).leave());
      case StageRoomEvent():
      case EngagementRoomEvent():
        _scheduleSilentRefresh();
      case KnownRoomEvent(type: 'REACTIONS'):
        _handleReactionEvent(event.raw);
      case KnownRoomEvent():
        _scheduleSilentRefresh();
      case UnknownRoomEvent():
        break;
    }
  }

  void _handleReactionEvent(Map<String, Object?> raw) {
    final myUserId = ref.read(authSessionProvider).userId;
    final single = raw['reaction'] as String?;
    final senderId = (raw['userId'] as String?) ?? (raw['senderId'] as String?);

    if (single != null) {
      if (senderId != null && senderId == myUserId) return;
      final label = senderId != null ? state.authorLabel(senderId) : null;
      _pushFloatingReaction(single, senderLabel: label);
      return;
    }
    final batch = raw['reactions'];
    if (batch is List) {
      for (final item in batch) {
        if (item is String) {
          _pushFloatingReaction(item);
        } else if (item is Map) {
          final code = item['reaction'] as String?;
          final uid =
              (item['userId'] as String?) ?? (item['senderId'] as String?);
          if (code == null || (uid != null && uid == myUserId)) continue;
          final label = uid != null ? state.authorLabel(uid) : null;
          _pushFloatingReaction(code, senderLabel: label);
        }
      }
    }
  }

  void _pushFloatingReaction(String code, {String? senderLabel}) {
    final match = BackendReaction.values.where((r) => r.code == code);
    final emoji = match.isNotEmpty ? match.first.emoji : code;
    final id = 'r_${++_reactionSeq}';
    final pill = FloatingReaction(id: id, emoji: emoji, senderLabel: senderLabel);

    final updated = [...state.floatingReactions, pill];
    state = state.copyWith(
      floatingReactions: updated.length > 8
          ? updated.sublist(updated.length - 8)
          : updated,
    );

    _reactionTimers[id] = Timer(const Duration(seconds: 3), () {
      _reactionTimers.remove(id);
      if (!ref.mounted) return;
      state = state.copyWith(
        floatingReactions:
            state.floatingReactions.where((r) => r.id != id).toList(),
      );
    });
  }

  void _onChatEvent(ChatRealtimeEvent event) {
    final roomId = state.roomId;
    if (roomId == null) return;
    if (event.roomId != null && event.roomId != roomId) return;

    switch (event) {
      case KnownChatEvent(type: 'COMMENT_POSTED'):
        final commentRaw = event.raw['comment'];
        final snap = state.snapshot;
        if (commentRaw is Map && snap != null) {
          final incoming =
              RoomComment.fromJson(commentRaw.cast<String, Object?>());
          final exists = snap.comments.any((c) => c.id == incoming.id);
          if (!exists) {
            state = state.copyWith(
              snapshot: snap.copyWith(comments: [...snap.comments, incoming]),
            );
          }
        } else {
          _scheduleSilentRefresh();
        }
      case KnownChatEvent(type: 'COMMENT_DELETED'):
        final snap = state.snapshot;
        final cid = event.commentId;
        if (snap != null && cid != null) {
          state = state.copyWith(
            snapshot: snap.copyWith(
              comments: snap.comments.where((c) => c.id != cid).toList(),
            ),
          );
        }
      case KnownChatEvent():
        _scheduleSilentRefresh();
      case UnknownChatEvent():
        break;
    }
  }

  Future<void> claimStage() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).claimStageSeat(roomId);
    await ref.read(liveKitRoomEngineProvider.notifier).setOnStage(true);
    await load(roomId, silent: true);
  }

  Future<void> leaveStage() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).leaveStageSeat(roomId);
    await ref.read(liveKitRoomEngineProvider.notifier).setOnStage(false);
    await load(roomId, silent: true);
  }

  Future<void> toggleMute() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    final nextMuted = !ref.read(liveKitRoomEngineProvider).isMuted;
    await ref.read(liveKitRoomEngineProvider.notifier).setMuted(nextMuted);
    await ref.read(roomsApiProvider).updateSelfMute(roomId, muted: nextMuted);
  }

  Future<void> toggleHandRaise() async {
    final roomId = state.roomId;
    final myUserId = ref.read(authSessionProvider).userId;
    if (roomId == null) return;
    if (state.isHandRaised(myUserId)) {
      await ref.read(roomsApiProvider).lowerHand(roomId);
    } else {
      await ref.read(roomsApiProvider).raiseHand(roomId);
    }
    await load(roomId, silent: true);
  }

  Future<void> promoteSpeaker(String targetUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).promoteSpeaker(roomId, targetUserId);
    await load(roomId, silent: true);
  }

  Future<void> demoteSpeaker(String targetUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).demoteSpeaker(roomId, targetUserId);
    await load(roomId, silent: true);
  }

  Future<void> toggleModerator(String targetUserId) async {
    final roomId = state.roomId;
    final snap = state.snapshot;
    if (roomId == null || snap == null) return;
    if (snap.moderators.contains(targetUserId)) {
      await ref.read(roomsApiProvider).revokeModerator(roomId, targetUserId);
    } else {
      await ref.read(roomsApiProvider).grantModerator(roomId, targetUserId);
    }
    await load(roomId, silent: true);
  }

  Future<void> kickParticipant(String targetUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).kickParticipant(roomId, targetUserId);
    await load(roomId, silent: true);
  }

  Future<void> dismissHandRaise(String targetUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).dismissHandRaise(roomId, targetUserId);
    await load(roomId, silent: true);
  }

  Future<void> transferHost(String toUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).transferHost(roomId, toUserId);
    await load(roomId, silent: true);
  }

  Future<void> toggleSpeakerHostMute(String targetUserId) async {
    final roomId = state.roomId;
    final snap = state.snapshot;
    if (roomId == null || snap == null) return;
    final isMuted = snap.hostMuted.contains(targetUserId);
    if (isMuted) {
      await ref.read(roomsApiProvider).unmuteSpeaker(roomId, targetUserId);
    } else {
      await ref.read(roomsApiProvider).muteSpeaker(roomId, targetUserId);
    }
    await load(roomId, silent: true);
  }

  Future<void> inviteToStage(String targetUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).inviteToStage(roomId, targetUserId);
    await load(roomId, silent: true);
  }

  Future<void> cancelStageInvite(String targetUserId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).cancelStageInvite(roomId, targetUserId);
    await load(roomId, silent: true);
  }

  Future<void> acceptStageInvite() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).acceptStageInvite(roomId);
    await ref.read(liveKitRoomEngineProvider.notifier).setOnStage(true);
    await load(roomId, silent: true);
  }

  Future<void> declineStageInvite() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).declineStageInvite(roomId);
    await load(roomId, silent: true);
  }

  Future<void> toggleMicroMic() async {
    final roomId = state.roomId;
    final snap = state.snapshot;
    if (roomId == null || snap == null) return;
    final next = !snap.microMicEnabled;
    await ref.read(roomsApiProvider).setMicroMic(roomId, enabled: next);
    await load(roomId, silent: true);
  }

  Future<void> sendReaction(BackendReaction reaction) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    _pushFloatingReaction(reaction.code, senderLabel: 'You');
    await ref.read(roomsApiProvider).sendReaction(roomId, reaction);
  }

  Future<void> postComment(String content, {String? replyTo}) async {
    final roomId = state.roomId;
    if (roomId == null || content.trim().isEmpty) return;
    final created = await ref
        .read(roomsApiProvider)
        .postComment(roomId, content: content, replyTo: replyTo);
    if (!ref.mounted || state.roomId != roomId) return;
    final snap = state.snapshot;
    if (snap != null && !snap.comments.any((c) => c.id == created.id)) {
      state = state.copyWith(
        snapshot: snap.copyWith(comments: [...snap.comments, created]),
      );
    }
  }

  Future<void> deleteComment(String commentId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).deleteComment(roomId, commentId);
    if (!ref.mounted || state.roomId != roomId) return;
    final snap = state.snapshot;
    if (snap != null) {
      state = state.copyWith(
        snapshot: snap.copyWith(
          comments: snap.comments.where((c) => c.id != commentId).toList(),
        ),
      );
    }
  }

  Future<void> togglePinComment(RoomComment comment) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    if (comment.isPinned) {
      await ref.read(roomsApiProvider).unpinComment(roomId, comment.id);
    } else {
      await ref.read(roomsApiProvider).pinComment(roomId, comment.id);
    }
    await load(roomId, silent: true);
  }

  Future<void> toggleCommentReaction(
    String commentId,
    BackendReaction reaction,
  ) async {
    final roomId = state.roomId;
    final snap = state.snapshot;
    if (roomId == null || snap == null) return;
    final currentMine = snap.commentReactions[commentId]?.mine;
    if (currentMine == reaction.code) {
      await ref
          .read(roomsApiProvider)
          .removeCommentReaction(roomId, commentId);
    } else {
      await ref.read(roomsApiProvider).reactToComment(
            roomId,
            commentId: commentId,
            reaction: reaction,
          );
    }
    await load(roomId, silent: true);
  }

  Future<void> toggleChatUserMute(String targetUserId) async {
    final roomId = state.roomId;
    final snap = state.snapshot;
    if (roomId == null || snap == null) return;
    if (snap.chatMutedUsers.contains(targetUserId)) {
      await ref.read(roomsApiProvider).unmuteChatUser(roomId, targetUserId);
    } else {
      await ref.read(roomsApiProvider).muteChatUser(roomId, targetUserId);
    }
    await load(roomId, silent: true);
  }

  Future<void> updateTopic(String text) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      await ref.read(roomsApiProvider).clearTopic(roomId);
    } else {
      await ref.read(roomsApiProvider).updateTopic(roomId, trimmed);
    }
    await load(roomId, silent: true);
  }

  Future<void> clearTopic() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).clearTopic(roomId);
    await load(roomId, silent: true);
  }

  Future<void> startActivity({
    required String type,
    String? prompt,
    String? answerText,
    List<String>? options,
    int? answerIndex,
    String? categoryLabel,
  }) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).startActivity(
          roomId,
          type: type,
          prompt: prompt,
          answerText: answerText,
          options: options,
          answerIndex: answerIndex,
          categoryLabel: categoryLabel,
        );
    if (!ref.mounted) return;
    state = state.copyWith(clearActivityChoice: true, wordGuessSubmitted: false);
    await load(roomId, silent: true);
  }

  Future<void> openPoll({
    required String question,
    required String optionA,
    required String optionB,
  }) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).openPoll(
          roomId,
          question: question,
          optionA: optionA,
          optionB: optionB,
        );
    state = state.copyWith(clearPollChoice: true);
    await load(roomId, silent: true);
  }

  Future<void> votePoll(String pollId, String choice) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    state = state.copyWith(myPollChoice: choice);
    await ref.read(roomsApiProvider).votePoll(
          roomId,
          pollId: pollId,
          choice: choice,
        );
    await load(roomId, silent: true);
  }

  Future<void> closePoll(String pollId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).closePoll(roomId, pollId);
    await load(roomId, silent: true);
  }

  Future<void> guessActivity(String activityId, int choice) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    state = state.copyWith(myActivityChoice: choice);
    await ref.read(roomsApiProvider).guessActivity(
          roomId,
          activityId: activityId,
          choice: choice,
        );
    await load(roomId, silent: true);
  }

  Future<void> submitWordGuess(String guess, {String? activityId}) async {
    final roomId = state.roomId;
    if (roomId == null || guess.trim().isEmpty) return;
    await ref.read(roomsApiProvider).submitWordGuess(
          roomId,
          guess: guess,
          activityId: activityId,
        );
    if (!ref.mounted) return;
    state = state.copyWith(wordGuessSubmitted: true);
    await load(roomId, silent: true);
  }

  Future<void> revealWordHint(String activityId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).revealWordHint(roomId, activityId);
    await load(roomId, silent: true);
  }

  Future<void> advanceWordChain(String activityId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).advanceWordChain(roomId, activityId);
    if (!ref.mounted) return;
    state = state.copyWith(wordGuessSubmitted: false);
    await load(roomId, silent: true);
  }

  Future<void> stopWordChain(String activityId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).stopWordChain(roomId, activityId);
    await load(roomId, silent: true);
  }

  Future<void> completeStory(String activityId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).completeStory(roomId, activityId);
    await load(roomId, silent: true);
  }

  Future<void> nextActivityTurn(String activityId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).nextActivityTurn(roomId, activityId);
    await load(roomId, silent: true);
  }

  Future<void> resolveCorrection(String commentId, String status) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).resolveCorrection(
          roomId,
          commentId: commentId,
          status: status,
        );
    await load(roomId, silent: true);
  }

  Future<String?> translateComment(
    String commentId, {
    required String targetLanguage,
  }) async {
    final roomId = state.roomId;
    if (roomId == null) return null;
    return ref.read(roomsApiProvider).translateComment(
          roomId,
          commentId: commentId,
          targetLanguage: targetLanguage,
        );
  }

  Future<void> submitStoryLine(String text, {String? activityId}) async {
    final roomId = state.roomId;
    if (roomId == null || text.trim().isEmpty) return;
    await ref.read(roomsApiProvider).submitStoryLine(
          roomId,
          text: text,
          activityId: activityId,
        );
    await load(roomId, silent: true);
  }

  Future<void> revealActivity(String activityId) async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).revealActivity(roomId, activityId);
    await load(roomId, silent: true);
  }

  Future<void> clearActivity() async {
    final roomId = state.roomId;
    if (roomId == null) return;
    await ref.read(roomsApiProvider).clearActivity(roomId);
    if (!ref.mounted) return;
    state = state.copyWith(clearActivityChoice: true, wordGuessSubmitted: false);
    await load(roomId, silent: true);
  }

  void reset() {
    _cancelTimers();
    state = const LiveRoomUiState();
  }
}

final liveRoomControllerProvider =
    NotifierProvider<LiveRoomController, LiveRoomUiState>(
  LiveRoomController.new,
);
