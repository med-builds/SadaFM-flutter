import 'package:sadafm_mobile/features/engagements/models/activity.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_input_mode.dart';
import 'package:sadafm_mobile/features/engagements/models/quiz_flag.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/models/room_session.dart';

/// Presentation priority, not authorization or a new participation state.
/// Only confirmed room data may make a live activity actionable.
enum ActivityAttention { idle, respond, facilitate, personalTurn }

/// Promote only a newly available alternate action. Completing the currently
/// visible response must not immediately hide its confirmation or result.
/// An actual personal turn can outrank an unresolved ordinary response.
bool shouldPromoteActivity({
  required ActivityAttention current,
  required ActivityAttention alternate,
  required ActivityAttention previousAlternate,
}) =>
    alternate.index > previousAlternate.index &&
    (current == ActivityAttention.idle ||
        (alternate == ActivityAttention.personalTurn &&
            current != ActivityAttention.personalTurn));

/// This is UI eligibility, not service authorization. Both compact and
/// expanded choices must use the same confirmed round and available clue.
bool canChooseActivityAnswer(JoinedRoom room, String me) {
  final game = room.activity;
  if (game == null ||
      (game['type'] != 'QUIZ_ROUND' && game['type'] != 'TWO_TRUTHS') ||
      game['answerIndex'] != null ||
      game['oddIndex'] != null ||
      game['answerText'] != null ||
      (game['type'] == 'TWO_TRUTHS' && game['authorId'] == me)) {
    return false;
  }
  final flag = game['flagAssetId'];
  if (game['type'] == 'QUIZ_ROUND' &&
      flag != null &&
      quizFlagCountry(flag) == null) {
    return false;
  }
  final options = game['options'] ?? game['statements'];
  return options is List &&
      options.isNotEmpty &&
      options.every((option) => option is String);
}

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
      if (canChooseActivityAnswer(room, me) &&
          room.snapshot['engagement']?['myGuess'] == null) {
        return ActivityAttention.respond;
      }
      return game['type'] == 'TWO_TRUTHS' && room.canManage
          ? ActivityAttention.facilitate
          : ActivityAttention.idle;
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
