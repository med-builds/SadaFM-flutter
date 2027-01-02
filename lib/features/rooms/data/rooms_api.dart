import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/http/dpop_interceptor.dart';
import '../../room/models/live_room_models.dart';
import '../models/voice_room_models.dart';

/// 1:1 port of `rooms-api.ts` and `voice-room-api.ts`.
final class RoomsApi {
  RoomsApi({required Dio dio}) : _dio = dio;

  static const _base = '/v1/voice-rooms';
  static const _defaultPageSize = 20;

  final Dio _dio;

  String _roomUrl(String roomId, String path) =>
      '$_base/${Uri.encodeComponent(roomId)}/$path';

  Future<List<VoiceRoomDto>> listRooms({
    String? targetLanguage,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      _base,
      queryParameters: {
        'size': _defaultPageSize,
        'expand': 'speakers',
        if (targetLanguage != null && targetLanguage.isNotEmpty)
          'targetLanguage': targetLanguage,
      },
      cancelToken: cancelToken,
    );
    final content = (res.data?['content'] as List?) ?? const [];
    return content
        .whereType<Map>()
        .map((e) => VoiceRoomDto.fromJson(e.cast<String, Object?>()))
        .toList();
  }

  Future<RoomSessionDto> createRoom({
    required String title,
    required String targetLanguage,
    required String nativeLanguage,
    String? topic,
    int maxStageSeats = 8,
  }) async {
    final res = await _dio.post<Map<String, Object?>>(
      _base,
      data: {
        'title': title.trim(),
        'targetLanguage': targetLanguage,
        'nativeLanguage': nativeLanguage,
        'maxStageSeats': maxStageSeats,
        if (topic != null && topic.trim().isNotEmpty) 'topic': topic.trim(),
      },
    );
    return RoomSessionDto.fromJson(res.data ?? const {});
  }

  Future<RoomSnapshot> getSnapshot(
    String roomId, {
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      _roomUrl(roomId, 'participants/snapshot'),
      cancelToken: cancelToken,
    );
    return RoomSnapshot.fromJson(res.data ?? const {});
  }

  Future<AudiencePageResult> getAudiencePage(
    String roomId, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    final res = await _dio.get<Map<String, Object?>>(
      _roomUrl(roomId, 'participants/audience'),
      queryParameters: {
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
      cancelToken: cancelToken,
    );
    return AudiencePageResult.fromJson(res.data ?? const {});
  }

  Future<RoomSessionDto> joinRoom(String roomId) async {
    final res = await _dio.post<Map<String, Object?>>(
      _roomUrl(roomId, 'participants/join'),
    );
    return RoomSessionDto.fromJson(res.data ?? const {});
  }

  Future<void> leaveRoom(String roomId, {String? successorUserId}) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'participants/leave'),
      data: successorUserId != null
          ? {'successorUserId': successorUserId}
          : null,
    );
  }

  Future<void> claimStageSeat(String roomId) async {
    await _dio.post<void>(_roomUrl(roomId, 'stage/join'));
  }

  Future<void> leaveStageSeat(String roomId) async {
    await _dio.post<void>(_roomUrl(roomId, 'stage/leave'));
  }

  Future<void> raiseHand(String roomId) async {
    await _dio.post<void>(_roomUrl(roomId, 'stage/raise-hand'));
  }

  Future<void> lowerHand(String roomId) async {
    await _dio.delete<void>(_roomUrl(roomId, 'stage/raise-hand'));
  }

  Future<void> promoteSpeaker(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/promote/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> demoteSpeaker(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/demote/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> grantModerator(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'moderators/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> revokeModerator(String roomId, String targetUserId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'moderators/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> kickParticipant(String roomId, String targetUserId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'participants/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> dismissHandRaise(String roomId, String targetUserId) async {
    await _dio.delete<void>(
      _roomUrl(
        roomId,
        'stage/raise-hand/${Uri.encodeComponent(targetUserId)}',
      ),
    );
  }

  Future<void> transferHost(String roomId, String toUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'transfer-host'),
      data: {'toUserId': toUserId},
    );
  }

  Future<void> muteSpeaker(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/mute/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> unmuteSpeaker(String roomId, String targetUserId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'stage/mute/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> inviteToStage(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/invite/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> cancelStageInvite(String roomId, String targetUserId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'stage/invite/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> acceptStageInvite(String roomId) async {
    await _dio.post<void>(_roomUrl(roomId, 'stage/invite/accept'));
  }

  Future<void> declineStageInvite(String roomId) async {
    await _dio.post<void>(_roomUrl(roomId, 'stage/invite/decline'));
  }

  Future<void> setMicroMic(String roomId, {required bool enabled}) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/micro-mic'),
      data: {'enabled': enabled},
    );
  }

  Future<void> joinMicroMic(String roomId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/micro-mic/join'),
      data: {'requestedMode': 'MICRO_MIC'},
    );
  }

  Future<void> promoteMicroMic(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/promote/${Uri.encodeComponent(targetUserId)}'),
      data: {'mode': 'MICRO_MIC'},
    );
  }

  Future<void> extendMicroMic(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(
        roomId,
        'stage/micro-mic/extend/${Uri.encodeComponent(targetUserId)}',
      ),
    );
  }

  Future<void> inviteToRoom(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'invites'),
      data: {'targetUserId': targetUserId},
    );
  }

  Future<void> inviteToChat(
    String roomId, {
    required String targetUserId,
    required String conversationId,
    required String clientMessageId,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'chat-invites'),
      data: {
        'targetUserId': targetUserId,
        'conversationId': conversationId,
        'clientMessageId': clientMessageId,
      },
    );
  }

  Future<void> updateNetworkMode(
    String roomId, {
    required String mode,
    required List<String> secondaryTrackSidsToDrop,
    required List<String> primaryTrackSidsToKeep,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'stage/network-mode'),
      data: {
        'mode': mode,
        'secondaryTrackSidsToDrop': secondaryTrackSidsToDrop,
        'primaryTrackSidsToKeep': primaryTrackSidsToKeep,
      },
    );
  }

  Future<void> updateSelfMute(String roomId, {required bool muted}) async {
    await _dio.put<void>(
      _roomUrl(roomId, 'stage/self-mute'),
      data: {'muted': muted},
    );
  }

  Future<void> sendKeepalive(String roomId) async {
    await _dio.post<void>(_roomUrl(roomId, 'keepalive'));
  }

  Future<void> sendReaction(String roomId, BackendReaction reaction) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'reactions'),
      data: {'reaction': reaction.code},
    );
  }

  Future<RoomComment> postComment(
    String roomId, {
    required String content,
    String? replyTo,
  }) async {
    final res = await _dio.post<Map<String, Object?>>(
      _roomUrl(roomId, 'comments'),
      data: {
        'type': 'TEXT',
        'content': content.trim(),
        if (replyTo != null) 'replyTo': replyTo,
      },
    );
    return RoomComment.fromJson(res.data ?? const {});
  }

  Future<void> deleteComment(String roomId, String commentId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'comments/${Uri.encodeComponent(commentId)}'),
    );
  }

  Future<void> pinComment(String roomId, String commentId) async {
    await _dio.put<void>(
      _roomUrl(roomId, 'comments/${Uri.encodeComponent(commentId)}/pin'),
      data: const <String, Object?>{},
    );
  }

  Future<void> unpinComment(String roomId, String commentId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'comments/${Uri.encodeComponent(commentId)}/pin'),
    );
  }

  Future<void> reactToComment(
    String roomId, {
    required String commentId,
    required BackendReaction reaction,
  }) async {
    await _dio.put<void>(
      _roomUrl(roomId, 'comments/${Uri.encodeComponent(commentId)}/reaction'),
      data: {'reaction': reaction.code},
    );
  }

  Future<void> removeCommentReaction(String roomId, String commentId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'comments/${Uri.encodeComponent(commentId)}/reaction'),
    );
  }

  Future<void> muteChatUser(String roomId, String targetUserId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'comments/mute/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> unmuteChatUser(String roomId, String targetUserId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'comments/mute/${Uri.encodeComponent(targetUserId)}'),
    );
  }

  Future<void> updateTopic(String roomId, String text) async {
    await _dio.put<void>(
      _roomUrl(roomId, 'comments/topic'),
      data: {'text': text.trim()},
    );
  }

  Future<void> clearTopic(String roomId) async {
    await _dio.delete<void>(_roomUrl(roomId, 'comments/topic'));
  }

  Future<void> startActivity(
    String roomId, {
    required String type,
    String? prompt,
    String? answerText,
    List<String>? options,
    int? answerIndex,
    String? categoryLabel,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity'),
      data: {
        'type': type,
        if (prompt != null && prompt.trim().isNotEmpty) 'prompt': prompt.trim(),
        if (answerText != null && answerText.trim().isNotEmpty)
          'answerText': answerText.trim(),
        if (options != null && options.isNotEmpty) 'options': options,
        if (answerIndex != null) 'answerIndex': answerIndex,
        if (categoryLabel != null && categoryLabel.trim().isNotEmpty)
          'categoryLabel': categoryLabel.trim(),
      },
    );
  }

  Future<void> openPoll(
    String roomId, {
    required String question,
    required String optionA,
    required String optionB,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/poll'),
      data: {
        'question': question.trim(),
        'optionA': optionA.trim(),
        'optionB': optionB.trim(),
      },
    );
  }

  Future<void> votePoll(
    String roomId, {
    required String pollId,
    required String choice,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/poll/vote'),
      data: {'id': pollId, 'choice': choice},
    );
  }

  Future<void> closePoll(String roomId, String pollId) async {
    await _dio.delete<void>(
      _roomUrl(roomId, 'activity/poll'),
      data: {'id': pollId},
    );
  }

  Future<void> guessActivity(
    String roomId, {
    required String activityId,
    required int choice,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/guess'),
      data: {'id': activityId, 'choice': choice},
    );
  }

  Future<void> submitWordGuess(
    String roomId, {
    required String guess,
    String? activityId,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/word-guess'),
      data: {
        'guess': guess.trim(),
        if (activityId != null) 'id': activityId,
      },
    );
  }

  Future<void> revealWordHint(String roomId, String activityId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/word-hint'),
      data: {'id': activityId},
    );
  }

  Future<void> advanceWordChain(String roomId, String activityId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/word-chain/next'),
      data: {'id': activityId},
    );
  }

  Future<void> stopWordChain(String roomId, String activityId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/word-chain/stop'),
      data: {'id': activityId},
    );
  }

  Future<void> submitStoryLine(
    String roomId, {
    required String text,
    String? activityId,
    int? expectedTurn,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/story-line'),
      data: {
        'text': text.trim(),
        if (activityId != null) 'id': activityId,
        if (expectedTurn != null) 'expectedTurn': expectedTurn,
      },
    );
  }

  Future<void> revealActivity(String roomId, String activityId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/reveal'),
      data: {'id': activityId},
    );
  }

  Future<void> submitStoryConsent(
    String roomId, {
    required String activityId,
    required String consent,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/story-consent'),
      data: {'id': activityId, 'consent': consent},
    );
  }

  Future<void> submitStatements(
    String roomId, {
    required String activityId,
    required List<String> statements,
    required int oddIndex,
    String? oddExplanation,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/statements'),
      data: {
        'id': activityId,
        'statements': statements,
        'oddIndex': oddIndex,
        if (oddExplanation != null) 'oddExplanation': oddExplanation,
      },
    );
  }

  Future<void> completeStory(String roomId, String activityId) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/complete'),
      data: {'id': activityId},
    );
  }

  Future<void> nextActivityTurn(
    String roomId,
    String activityId, {
    String? speakerUserId,
    int? expectedTurn,
  }) async {
    await _dio.post<void>(
      _roomUrl(roomId, 'activity/next-turn'),
      data: {
        'id': activityId,
        if (speakerUserId != null) 'speakerUserId': speakerUserId,
        if (expectedTurn != null) 'expectedTurn': expectedTurn,
      },
    );
  }

  Future<void> resolveCorrection(
    String roomId, {
    required String commentId,
    required String status,
  }) async {
    await _dio.put<void>(
      _roomUrl(
        roomId,
        'comments/${Uri.encodeComponent(commentId)}/correction-resolution',
      ),
      data: {'status': status},
    );
  }

  Future<String?> translateComment(
    String roomId, {
    required String commentId,
    required String targetLanguage,
  }) async {
    final res = await _dio.post<Map<String, Object?>>(
      _roomUrl(
        roomId,
        'comments/${Uri.encodeComponent(commentId)}/translation',
      ),
      data: {'targetLanguage': targetLanguage},
    );
    return res.data?['translatedText'] as String?;
  }

  Future<void> clearActivity(String roomId) async {
    await _dio.delete<void>(_roomUrl(roomId, 'activity'));
  }
}

final roomsApiProvider = Provider<RoomsApi>((ref) {
  return RoomsApi(dio: ref.watch(dioProvider));
});
