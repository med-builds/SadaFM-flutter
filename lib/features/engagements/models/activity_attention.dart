import 'package:sadafm_mobile/features/engagements/models/activity.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_input_mode.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/models/room_session.dart';

/// Presentation priority, not authorization or a new participation state.
/// Only confirmed room data may make a live activity actionable.
enum ActivityAttention { idle, respond, facilitate, personalTurn }

ActivityAttention livePollAttention(JoinedRoom room) =>
    room.poll?['status'] == 'OPEN' &&
        room.snapshot['engagement']?['myPollVote'] == null
    ? ActivityAttention.respond
    : ActivityAttention.idle;

ActivityAttention liveGameAttention(JoinedRoom room, String me) {
  final game = room.activity;
  if (game == null) return ActivityAttention.idle;
  final yourTurn = room.activityTurnUserId == me && room.role != 'LISTENER';
  final input = ActivityInputMode.forRoom(room, me);
  switch (game['type']) {
    case 'HOT_SEAT':
      if (yourTurn) return ActivityAttention.personalTurn;
      return room.canManage && room.activityTurnUserId == null
          ? ActivityAttention.facilitate
          : ActivityAttention.idle;
    case 'FINISH_SENTENCE':
      if (game['status'] == 'COMPLETED') return ActivityAttention.idle;
      if (input == ActivityInputMode.story) {
        return ActivityAttention.personalTurn;
      }
      return game['storyLineSubmitted'] == true && (yourTurn || room.canManage)
          ? ActivityAttention.facilitate
          : ActivityAttention.idle;
    case 'WORD_CHALLENGE':
      if (input == ActivityInputMode.word) return ActivityAttention.respond;
      final chain = game['wordChain'];
      final remaining = chain is Map ? chain['remainingCount'] : null;
      return (game['answerText'] == null &&
                  (game['authorId'] == me || room.canManage)) ||
              (game['answerText'] != null &&
                  room.canManage &&
                  remaining is int &&
                  remaining > 0)
          ? ActivityAttention.facilitate
          : ActivityAttention.idle;
    case 'QUIZ_ROUND':
    case 'TWO_TRUTHS':
      if (game['answerIndex'] != null ||
          game['oddIndex'] != null ||
          game['answerText'] != null) {
        return ActivityAttention.idle;
      }
      if (game['type'] == 'TWO_TRUTHS' && game['authorId'] == me) {
        return ActivityAttention.facilitate;
      }
      final options = game['options'] ?? game['statements'];
      if (options is List &&
          options.isNotEmpty &&
          room.snapshot['engagement']?['myGuess'] == null) {
        return ActivityAttention.respond;
      }
      return ActivityAttention.idle;
    default:
      return ActivityAttention.idle;
  }
}

/// Offline fixture responses never become a live participation contract.
ActivityAttention previewAttention(RoomSession session, DemoActivity activity) {
  if (!session.activities.contains(activity)) return ActivityAttention.idle;
  final response = session.responseFor(activity);
  return switch (activity) {
    DemoActivity.poll || DemoActivity.quiz || DemoActivity.twoTruths =>
      response.choice == null
          ? ActivityAttention.respond
          : ActivityAttention.idle,
    DemoActivity.storyChain when session.previewStoryCompleted =>
      ActivityAttention.idle,
    DemoActivity.storyChain || DemoActivity.hotSeat || DemoActivity.wordClue =>
      response.answer.isEmpty
          ? ActivityAttention.respond
          : ActivityAttention.idle,
  };
}

/// Stable ordering: preserve the existing server/fixture order on ties.
DemoActivity? preferredPreviewActivity(RoomSession session) {
  DemoActivity? preferred;
  for (final activity in session.activities) {
    if (preferred == null ||
        previewAttention(session, activity).index >
            previewAttention(session, preferred).index) {
      preferred = activity;
    }
  }
  return preferred;
}
