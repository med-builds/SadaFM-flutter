import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/engagements/data/engagement_api.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_story.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_attention.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_input_constraints.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';

final liveActivityActionsProvider =
    Provider.family<LiveActivityActions, LiveVoice>(
      (ref, voice) => LiveActivityActions(voice, EngagementApi(voice.api.http)),
    );

class LiveActivityActions {
  const LiveActivityActions(this._voice, this._api);

  final LiveVoice _voice;
  final EngagementApi _api;

  Future<bool> start(Map<String, Object> fields) =>
      validActivityDuration(fields['type'], fields['durationSeconds'])
      ? _launch((roomId) => _api.start(roomId, fields), poll: false)
      : Future.value(false);

  Future<bool> openPoll(
    String question,
    String optionA,
    String optionB, {
    int? durationSeconds,
    bool? hideResultsUntilClose,
    bool? anonymous,
  }) =>
      !validActivityText(question, 140) ||
          !validActivityText(optionA, 60) ||
          !validActivityText(optionB, 60) ||
          !validActivityDuration('POLL', durationSeconds)
      ? Future.value(false)
      : _launch(
          (roomId) => _api.openPoll(
            roomId,
            question.trim(),
            optionA.trim(),
            optionB.trim(),
            durationSeconds: durationSeconds,
            hideResultsUntilClose: hideResultsUntilClose,
            anonymous: anonymous,
          ),
          poll: true,
        );

  Future<bool> _launch(
    Future<Object?> Function(String roomId) action, {
    required bool poll,
  }) async {
    final id = _voice.roomId;
    bool canLaunch() {
      final current = _voice.joined;
      return id != null &&
          _voice.roomId == id &&
          _voice.connected &&
          _voice.fresh &&
          !_voice.busy &&
          current != null &&
          current.room.id == id &&
          (poll ? current.canOpenPoll : current.canStartGame);
    }

    if (!canLaunch()) return false;
    // The backend start/open operations replace the existing slot. Do not
    // overwrite a game or poll that appeared while the editor was open.
    await _voice.refreshAfterCurrent();
    if (!canLaunch()) return false;
    return _perform(action);
  }

  bool _currentActivity(String activityId, {bool manage = false}) {
    final current = _voice.joined;
    return current != null &&
        current.room.id == _voice.roomId &&
        current.activity?['id'] == activityId &&
        (!manage || current.canManage);
  }

  bool _currentPoll(String pollId, {bool manage = false}) {
    final current = _voice.joined;
    return current != null &&
        current.room.id == _voice.roomId &&
        current.poll?['id'] == pollId &&
        current.poll?['status'] == 'OPEN' &&
        (!manage || current.canManage);
  }

  Future<bool> vote(String pollId, String choice) async {
    if (!_currentPoll(pollId) ||
        (choice != 'A' && choice != 'B') ||
        _voice.joined?.snapshot['engagement']?['myPollVote'] == choice) {
      return false;
    }
    if (activityDeadlineElapsed(
      _voice.joined?.poll?['endsAt'],
      _voice.serverNowMillis,
    )) {
      await _voice.refreshAfterCurrent();
      return false;
    }
    final roomId = _voice.roomId;
    final acknowledged = await _perform(
      (roomId) => _voice.api.vote(roomId, pollId, choice),
    );
    // The server can return success with a CLOSED poll without recording
    // the late vote. Only the authenticated snapshot confirms the selection.
    final confirmed =
        _voice.roomId == roomId &&
        _voice.fresh &&
        _voice.joined?.poll?['id'] == pollId &&
        _voice.joined?.snapshot['engagement']?['myPollVote'] == choice;
    if (confirmed && !acknowledged) {
      _voice.error = null;
      _voice.notifyListeners();
    }
    return confirmed;
  }

  Future<bool> closePoll(String pollId) => _currentPoll(pollId, manage: true)
      ? _perform((roomId) => _api.closeCurrentPoll(roomId, pollId))
      : Future.value(false);

  Future<bool> submitTruths(
    String activityId,
    String me,
    List<String> statements,
    int oddIndex,
  ) async {
    final room = _voice.joined;
    if (!_currentActivity(activityId) ||
        room == null ||
        !canSubmitTruthsStatements(room, me) ||
        !validTruthsStatements(statements, oddIndex)) {
      return false;
    }
    final roomId = _voice.roomId;
    final submitted = statements.map((value) => value.trim()).toList();
    final acknowledged = await _perform(
      (id) => _api.submitTruths(id, activityId, submitted, oddIndex),
    );
    final current = _voice.joined;
    if (_voice.roomId != roomId ||
        !_voice.fresh ||
        current == null ||
        !_currentActivity(activityId) ||
        !truthsStatementsReady(current) ||
        current.activity?['authorId'] != me) {
      return false;
    }
    final confirmed = (current.activity!['statements'] as List).cast<String>();
    // The index is intentionally private until reveal. A lost response can
    // only confirm the published statements and author, not the secret index.
    final matches = submitted.indexed.every(
      (entry) => confirmed[entry.$1] == entry.$2,
    );
    if (!acknowledged && matches) {
      _voice.error = null;
      _voice.notifyListeners();
    }
    return acknowledged || matches;
  }

  Future<bool> guess(String activityId, int choice) async {
    if (!_currentActivity(activityId)) return false;
    final room = _voice.joined!;
    final activity = room.activity!;
    final options = activity['options'] ?? activity['statements'];
    if (options is! List ||
        choice < 0 ||
        choice >= options.length ||
        activity['answerIndex'] != null ||
        activity['oddIndex'] != null ||
        activity['answerText'] != null ||
        room.snapshot['engagement']?['myGuess'] == choice) {
      return false;
    }
    if (activity['type'] == 'QUIZ_ROUND' &&
        activityDeadlineElapsed(activity['endsAt'], _voice.serverNowMillis)) {
      await _voice.refreshAfterCurrent();
      return false;
    }
    final roomId = _voice.roomId;
    final acknowledged = await _perform(
      (roomId) => _api.guess(roomId, activityId, choice),
    );
    final confirmed =
        _voice.roomId == roomId &&
        _voice.fresh &&
        _voice.joined?.activity?['id'] == activityId &&
        _voice.joined?.snapshot['engagement']?['myGuess'] == choice;
    if (confirmed && !acknowledged) {
      _voice.error = null;
      _voice.notifyListeners();
    }
    return confirmed;
  }

  Future<bool> reveal(String activityId) =>
      _currentActivity(activityId) &&
          (_voice.joined?.activity?['type'] != 'TWO_TRUTHS' ||
              truthsStatementsReady(_voice.joined!))
      ? _perform((roomId) => _api.reveal(roomId, activityId))
      : Future.value(false);

  Future<bool> nextTurn(
    String activityId, {
    int? expectedTurn,
    String? speakerUserId,
  }) {
    final room = _voice.joined;
    if (!_currentActivity(activityId) ||
        room == null ||
        (expectedTurn != null && room.activity?['turn'] != expectedTurn) ||
        (speakerUserId != null &&
            (!room.canManage ||
                !room.speakers.any(
                  (speaker) => speaker.id == speakerUserId,
                )))) {
      return Future.value(false);
    }
    return _perform(
      (roomId) => _api.nextTurn(
        roomId,
        activityId,
        expectedTurn: expectedTurn,
        speakerUserId: speakerUserId,
      ),
    );
  }

  Future<bool> advanceWordChain(String activityId) {
    final activity = _voice.joined?.activity;
    final remaining = activity?['wordChain']?['remainingCount'];
    return _currentActivity(activityId, manage: true) &&
            activity?['type'] == 'WORD_CHALLENGE' &&
            activity?['answerText'] != null &&
            remaining is int &&
            remaining > 0
        ? _perform((roomId) => _api.advanceWordChain(roomId, activityId))
        : Future.value(false);
  }

  Future<bool> stopWordChain(String activityId) =>
      _currentActivity(activityId, manage: true)
      ? _perform((roomId) => _api.stopWordChain(roomId, activityId))
      : Future.value(false);

  Future<bool> hint(String activityId) =>
      _currentActivity(activityId, manage: true) &&
          _voice.joined?.activity?['canRevealWordHint'] == true &&
          _voice.joined?.activity?['answerText'] == null
      ? _perform((roomId) => _api.hint(roomId, activityId))
      : Future.value(false);

  Future<bool> wordGuess(String guess, {String? activityId}) =>
      !validActivityText(guess, 120) ||
          (activityId != null && !_currentActivity(activityId))
      ? Future.value(false)
      : _perform(
          (roomId) =>
              _api.wordGuess(roomId, guess.trim(), activityId: activityId),
        );

  Future<bool> storyLine(
    String text, {
    String? activityId,
    int? expectedTurn,
  }) =>
      !validActivityText(text, 300) ||
          (activityId != null && !_currentActivity(activityId)) ||
          (expectedTurn != null &&
              _voice.joined?.activity?['turn'] != expectedTurn)
      ? Future.value(false)
      : _perform(
          (roomId) => _api.storyLine(
            roomId,
            text.trim(),
            activityId: activityId,
            expectedTurn: expectedTurn,
          ),
        );

  Future<bool> completeStory(String activityId) {
    final room = _voice.joined;
    final activity = room?.activity;
    if (!_currentActivity(activityId) ||
        room?.isHost != true ||
        activity == null ||
        activity['type'] != 'FINISH_SENTENCE' ||
        ActivityStory(activity).completed ||
        ActivityStory(activity).lineCount < 1) {
      return Future.value(false);
    }
    return _perform((id) => _api.completeStory(id, activityId));
  }

  Future<bool> storyConsent(
    String activityId,
    String me,
    StoryConsent consent,
  ) {
    final activity = _voice.joined?.activity;
    if (!_currentActivity(activityId) ||
        activity == null ||
        activity['type'] != 'FINISH_SENTENCE') {
      return Future.value(false);
    }
    final story = ActivityStory(activity);
    if (!story.completed ||
        !story.isContributor(me) ||
        story.consentOf(me) == consent) {
      return Future.value(false);
    }
    // No identity in the payload: the authenticated backend owns the caller.
    return _perform((id) => _api.storyConsent(id, activityId, consent.code));
  }

  Future<bool> clearActivity(String activityId) async {
    final roomId = _voice.roomId;
    if (!_currentActivity(activityId, manage: true) ||
        !_voice.connected ||
        !_voice.fresh ||
        _voice.busy) {
      return false;
    }
    // The DELETE route has no activity ID. Verify the selected round again
    // before touching the current activity, without modifying the API contract.
    await _voice.refreshAfterCurrent();
    if (_voice.roomId != roomId ||
        !_currentActivity(activityId, manage: true)) {
      return false;
    }
    return _perform(_api.clearActivity);
  }

  Future<bool> _perform(Future<Object?> Function(String roomId) action) =>
      _voice.perform((roomId) async {
        await action(roomId);
      });
}
