import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_host_leave_sheet.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_session_sheet.dart';

/// Preserve the existing host handoff and never leave a different session.
///
/// With [confirm], every role gets the same first step: one leave
/// confirmation, then — for a host with guests — the successor choice.
/// Callers that already confirmed (room switch, create-room switch, live
/// activity entry) leave it off so nobody is asked twice.
Future<bool> leaveLiveRoom(
  BuildContext context,
  LiveVoice voice,
  String myId, {
  bool Function()? stillCurrent,
  bool confirm = false,
}) async {
  final roomId = voice.roomId;
  if (roomId == null || voice.busy || stillCurrent?.call() == false) {
    return false;
  }
  final room = voice.joined;
  final guests = room?.role == 'HOST'
      ? {
          for (final participant in [...room!.speakers, ...room.audience])
            if (participant.id != myId) participant.id: participant,
        }
      : const <String, Never>{};
  if (confirm) {
    final confirmed = await confirmRoomSessionAction(
      context,
      voice,
      context.l.leaveConfirm,
      description: guests.isEmpty ? null : context.l.chooseHost,
      action: context.l.leave,
      isDestructive: true,
    );
    if (!confirmed ||
        !context.mounted ||
        voice.roomId != roomId ||
        voice.busy ||
        stillCurrent?.call() == false) {
      return false;
    }
  }
  String? successor;
  if (room?.role == 'HOST' && guests.isNotEmpty) {
    final result = await showRoomSessionSheet<String>(
      context: context,
      voice: voice,
      builder: (sheetContext) => RoomHostLeaveSheet(
        successors: guests.values.toList(),
        onSelect: (userId) => Navigator.pop(sheetContext, userId),
      ),
    );
    if (result == null) return false;
    successor = result.isEmpty ? null : result;
  } else if (room?.role == 'HOST' && room!.room.count > 1) {
    // Guests exist but none are loaded yet; refresh rather than abandon
    // the room without a handoff choice.
    await voice.refresh();
    return false;
  }
  if (!context.mounted ||
      voice.roomId != roomId ||
      voice.busy ||
      stillCurrent?.call() == false) {
    return false;
  }
  await voice.leave(successor: successor);
  return voice.roomId == null;
}
