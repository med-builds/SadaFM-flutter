/// Only presentation state from the active, authenticated audio session.
/// Titles, room IDs, participants, messages and activity content never leave
/// Flutter for the lock screen.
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
});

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
  return (
    phase: phase,
    microphoneOn: microphoneOn,
    deadlineMillis: switch (phase) {
      RoomLiveActivityPhase.stageInvite => invite,
      RoomLiveActivityPhase.microMic => microMic,
      RoomLiveActivityPhase.yourTurn => turn,
      _ => null,
    },
  );
}
