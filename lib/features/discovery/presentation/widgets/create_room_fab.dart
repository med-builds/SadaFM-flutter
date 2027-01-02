import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/keyboard_visibility.dart';
import 'package:sadafm_mobile/design_system/platform_navigation.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';

/// The native Rooms action sits above the tabs and persistent room player.
class CreateRoomFab extends StatelessWidget {
  const CreateRoomFab({required this.onPressed, super.key});

  final VoidCallback? onPressed;

  // Extra scroll extent, not a shelf: the last action can scroll past the FAB.
  static const _lap = 56.0 + Space.lg;

  static bool visible(BuildContext context) =>
      SadaPlatformNavigation.usesMobileBar(context) &&
      MediaQuery.sizeOf(context).width < SadaBreakpoints.navigationRail &&
      !SadaKeyboardVisibility.visibleOf(context);

  static double scrollClearance(BuildContext context) =>
      visible(context) ? _lap : 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // Web mobile FAB: 56dp primary, 20dp radius, no elevation.
    final pressShape = SadaShapes.press(
      context,
      rest: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      pressed: SadaShapes.large,
    );
    return FloatingActionButton(
      key: const ValueKey('sada-nav-create'),
      heroTag: null,
      tooltip: context.l.startRoom,
      onPressed: onPressed,
      shape: WidgetStateOutlinedBorder.resolveWith(pressShape.resolve),
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
      disabledElevation: 0,
      backgroundColor: onPressed == null
          ? colors.surfaceContainerHigh
          : colors.primary,
      foregroundColor: onPressed == null
          ? colors.onSurfaceVariant
          : colors.onPrimary,
      child: const Icon(Icons.add_rounded),
    );
  }
}
