import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoModalPopupRoute;
import 'package:sadafm_mobile/design_system/content_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_context_header.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_cupertino_dock_button.dart';

// Keep existing room-scoped callers unchanged; presentation is shared.
ScrollController? roomSheetScrollController(BuildContext context) =>
    sadaSheetScrollController(context);

Future<T?> showRoomContentSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool? showDragHandle,
  Color? barrierColor,
  ShapeBorder? shape,
  bool wideDialog = false,
  double? iosTopGap,
}) => showSadaContentSheet<T>(
  context: context,
  builder: builder,
  isScrollControlled: isScrollControlled,
  showDragHandle: showDragHandle,
  barrierColor: barrierColor,
  shape: shape,
  wideDialog: wideDialog,
  iosTopGap: iosTopGap,
);

/// Dismiss only this room's sheet if its session is released. Reconnecting
/// keeps the room ID, so a temporary connection loss does not discard forms.
Future<T?> showRoomSessionSheet<T>({
  required BuildContext context,
  required LiveVoice voice,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool asDialog = false,
  bool adaptiveSheet = false,
  bool adaptiveDialog = false,
  String? cupertinoBarrierLabel,
  bool? showDragHandle,
  Color? barrierColor,
}) async {
  final roomId = voice.roomId;
  if (roomId == null) return null;
  ModalRoute<T>? sheet;
  var removalScheduled = false;

  void onSessionChanged() {
    if (voice.roomId == roomId || removalScheduled) return;
    removalScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      removalScheduled = false;
      final route = sheet;
      if (voice.roomId != roomId && route != null && route.isActive) {
        route.navigator?.removeRoute(route);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  voice.addListener(onSessionChanged);
  try {
    Widget buildRoute(BuildContext context) {
      sheet = ModalRoute.of<T>(context);
      onSessionChanged();
      return builder(context);
    }

    if (cupertinoBarrierLabel != null) {
      return await Navigator.of(context, rootNavigator: true).push(
        CupertinoModalPopupRoute<T>(
          barrierLabel: cupertinoBarrierLabel,
          semanticsDismissible: true,
          builder: buildRoute,
        ),
      );
    }
    if (adaptiveDialog) {
      return await showAdaptiveDialog<T>(
        context: context,
        barrierLabel: context.l.close,
        builder: buildRoute,
      );
    }
    if (asDialog) {
      return await showDialog<T>(context: context, builder: buildRoute);
    }
    if (adaptiveSheet) {
      return await showRoomContentSheet<T>(
        context: context,
        builder: buildRoute,
        isScrollControlled: isScrollControlled,
        showDragHandle: showDragHandle,
        barrierColor: barrierColor,
      );
    }
    return await showModalBottomSheet<T>(
      context: context,
      useSafeArea: true,
      isScrollControlled: isScrollControlled,
      showDragHandle: showDragHandle,
      barrierColor: barrierColor,
      sheetAnimationStyle: SadaMotion.controlSheet(context),
      builder: buildRoute,
    );
  } finally {
    voice.removeListener(onSessionChanged);
  }
}

/// A confirmation cannot outlive the room whose action it would authorize.
Future<bool> confirmRoomSessionAction(
  BuildContext context,
  LiveVoice voice,
  String title, {
  String? description,
  required String action,
  bool isDestructive = false,
  IconData? icon,
}) async {
  final id = voice.roomId;
  final confirmed = await showRoomSessionSheet<bool>(
    context: context,
    voice: voice,
    adaptiveDialog: true,
    builder: (context) {
      final dialog = actionConfirmationDialog(
        context,
        title,
        description: description,
        action: action,
        isDestructive: isDestructive,
        icon: icon,
      );
      return usesCupertinoRoomControls(context)
          ? roomCupertinoSheetTheme(context, heading: title, child: dialog)
          : dialog;
    },
  );
  return confirmed == true && voice.roomId == id;
}
