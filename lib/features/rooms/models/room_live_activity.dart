/// Only presentation state from the active, authenticated audio session.
/// Only aggregate language/count may supplement the status. Titles, room IDs,
/// participant identities, messages and prompts never leave Flutter.
enum RoomLiveActivityPhase {
  listening,
  muted,
  speaking,
  reconnecting,
  stageInvite,
  microMic,
  yourTurn,
}

typedef RoomLiveActivityStatus = ({
  RoomLiveActivityPhase phase,
  bool microphoneOn,
  int? deadlineMillis,
  int? timerStartedAtMillis,
  String? roleBadge,
  String? language,
  int? participantCount,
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
}) {
  int? future(int? value) => value != null && value > nowMillis ? value : null;
  final invite = future(inviteDeadline);
  final microMic = future(microMicDeadline);
  final turn = future(turnDeadline);
  final phase = !fresh || reconnecting
      ? RoomLiveActivityPhase.reconnecting
      : listener && invite != null
      ? RoomLiveActivityPhase.stageInvite
      : !listener && microMic != null
      ? RoomLiveActivityPhase.microMic
      : yourTurn && (turnDeadline == null || turn != null)
      ? RoomLiveActivityPhase.yourTurn
      : microphoneOn
      ? RoomLiveActivityPhase.speaking
      : listener
      ? RoomLiveActivityPhase.listening
      : RoomLiveActivityPhase.muted;
  final deadline = switch (phase) {
    RoomLiveActivityPhase.stageInvite => invite,
    RoomLiveActivityPhase.microMic => microMic,
    RoomLiveActivityPhase.yourTurn => turn,
    _ => null,
  };
  final start = switch (phase) {
    RoomLiveActivityPhase.microMic => microMicStartedAt,
    RoomLiveActivityPhase.yourTurn => turnStartedAt,
    _ => null,
  };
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
    deadlineMillis: deadline,
  );
}
