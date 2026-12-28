/// Only presentation state from the active, authenticated audio session.
/// Only aggregate room context and a confirmed speaking identity may
/// supplement the status. Room IDs, user IDs, messages and prompts stay private.
enum RoomLiveActivityPhase {
  listening,
  muted,
  speaking,
  reconnecting,
  stageInvite,
  microMic,
  yourTurn,
  activityResponse,
}

/// Known server activity categories only; prompts and answers never leave
/// the app. Context is secondary to a confirmed speaker or personal turn.
enum RoomLiveActivityKind {
  quiz,
  wordClue,
  hotSeat,
  twoTruths,
  storyChain,
  poll,
}

RoomLiveActivityKind? liveActivityKindForType(Object? type) => switch (type) {
  'QUIZ_ROUND' => RoomLiveActivityKind.quiz,
  'WORD_CHALLENGE' => RoomLiveActivityKind.wordClue,
  'HOT_SEAT' => RoomLiveActivityKind.hotSeat,
  'TWO_TRUTHS' => RoomLiveActivityKind.twoTruths,
  'FINISH_SENTENCE' => RoomLiveActivityKind.storyChain,
  _ => null,
};

typedef RoomLiveResponse = ({
  RoomLiveActivityKind kind,
  int? deadline,
  int? startedAt,
});

/// Personal turn precedence is handled separately. For ordinary responses,
/// prefer the earliest real deadline; a tie consistently prefers the game.
RoomLiveResponse? chooseRoomLiveResponse({
  required int nowMillis,
  RoomLiveResponse? game,
  RoomLiveResponse? poll,
}) {
  bool valid(RoomLiveResponse? response) =>
      response != null &&
      const {
        RoomLiveActivityKind.quiz,
        RoomLiveActivityKind.wordClue,
        RoomLiveActivityKind.twoTruths,
        RoomLiveActivityKind.poll,
      }.contains(response.kind) &&
      (response.deadline == null || response.deadline! > nowMillis);
  final a = valid(game) ? game : null;
  final b = valid(poll) ? poll : null;
  if (a == null) return b;
  if (b == null) return a;
  if (b.deadline != null && (a.deadline == null || b.deadline! < a.deadline!)) {
    return b;
  }
  return a;
}

typedef RoomLiveActivityStatus = ({
  RoomLiveActivityPhase phase,
  bool microphoneOn,
  int? deadlineMillis,
  int? timerStartedAtMillis,
  String? roleBadge,
  String? language,
  int? participantCount,
  String? speakerName,
  String? speakerAvatar,
  int? speakerEnergy,
  RoomLiveActivityKind? activityKind,
  bool stageMic,
});

final _activityLanguageCode = RegExp(r'^[a-z]{2,3}$');

RoomLiveActivityStatus selectRoomLiveActivity({
  required bool fresh,
  required bool reconnecting,
  required bool listener,
  required bool microphoneOn,
  required int nowMillis,
  int? inviteDeadline,
  int? microMicDeadline,
  bool yourTurn = false,
  int? turnDeadline,
  int? microMicStartedAt,
  int? turnStartedAt,
  String? roleBadge,
  String? language,
  int? participantCount,
  String? speakerName,
  String? speakerAvatar,
  int? speakerEnergy,
  RoomLiveActivityKind? activityKind,
  RoomLiveResponse? response,
  bool localSpeaker = false,
}) {
  int? future(int? value) => value != null && value > nowMillis ? value : null;
  final invite = future(inviteDeadline);
  final microMic = future(microMicDeadline);
  final turn = future(turnDeadline);
  final actionable = chooseRoomLiveResponse(
    nowMillis: nowMillis,
    game: response,
  );
  final phase = !fresh || reconnecting
      ? RoomLiveActivityPhase.reconnecting
      : listener && invite != null
      ? RoomLiveActivityPhase.stageInvite
      : !listener && microMic != null
      ? RoomLiveActivityPhase.microMic
      : !listener && yourTurn && (turnDeadline == null || turn != null)
      ? RoomLiveActivityPhase.yourTurn
      : actionable != null
      ? RoomLiveActivityPhase.activityResponse
      : microphoneOn
      ? RoomLiveActivityPhase.speaking
      : listener
      ? RoomLiveActivityPhase.listening
      : RoomLiveActivityPhase.muted;
  final deadline = switch (phase) {
    RoomLiveActivityPhase.stageInvite => invite,
    RoomLiveActivityPhase.microMic => microMic,
    RoomLiveActivityPhase.yourTurn => turn,
    RoomLiveActivityPhase.activityResponse => actionable?.deadline,
    _ => null,
  };
  final start = switch (phase) {
    RoomLiveActivityPhase.microMic => microMicStartedAt,
    RoomLiveActivityPhase.yourTurn => turnStartedAt,
    RoomLiveActivityPhase.activityResponse => actionable?.startedAt,
    _ => null,
  };
  final confirmedName = fresh && !reconnecting
      ? _safeSpeakerName(speakerName)
      : null;
  return (
    phase: phase,
    roleBadge:
        fresh &&
            !reconnecting &&
            const {'host', 'moderator'}.contains(roleBadge)
        ? roleBadge
        : null,
    timerStartedAtMillis:
        start != null &&
            deadline != null &&
            start > 0 &&
            start <= nowMillis &&
            start < deadline
        ? start
        : null,
    microphoneOn: microphoneOn,
    language:
        fresh &&
            !reconnecting &&
            language != null &&
            _activityLanguageCode.hasMatch(language)
        ? language
        : null,
    participantCount:
        fresh &&
            !reconnecting &&
            participantCount != null &&
            participantCount > 0 &&
            participantCount <= 10000
        ? participantCount
        : null,
    speakerName: confirmedName,
    speakerAvatar: confirmedName != null ? speakerAvatar : null,
    speakerEnergy:
        confirmedName != null &&
            speakerEnergy != null &&
            speakerEnergy >= 1 &&
            speakerEnergy <= 4
        ? speakerEnergy
        : null,
    activityKind: phase == RoomLiveActivityPhase.activityResponse
        ? actionable?.kind
        : fresh &&
              !reconnecting &&
              (phase == RoomLiveActivityPhase.yourTurn ||
                  (confirmedName != null &&
                      const {
                        RoomLiveActivityPhase.listening,
                        RoomLiveActivityPhase.muted,
                        RoomLiveActivityPhase.speaking,
                      }.contains(phase)))
        ? activityKind
        : null,
    stageMic:
        phase == RoomLiveActivityPhase.microMic &&
        localSpeaker &&
        microphoneOn &&
        confirmedName != null,
    deadlineMillis: deadline,
  );
}

// Keep native payloads bounded and single-line; do not allow invisible
// controls or direction overrides to masquerade as system status text.
String? _safeSpeakerName(String? value) {
  if (value == null) return null;
  final visible = value
      .replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]'), '')
      .trim();
  if (visible.isEmpty) return null;
  return String.fromCharCodes(visible.runes.take(48));
}

/// Four coarse bands of LiveKit's documented 0...1 audio-level sample.
/// This is a visual level indicator, never audio samples or a waveform history.
int? quantizeRoomVoiceEnergy(double value) {
  if (!value.isFinite || value < 0 || value > 1) return null;
  return value < .12
      ? 1
      : value < .3
      ? 2
      : value < .6
      ? 3
      : 4;
}
