import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';

/// Placeholder shapes for a primary tab's first load (Rooms, People, Chats,
/// Alerts). Use these instead of a bare spinner when the loaded layout is a
/// list of rows or cards, so content does not jump when it arrives.
///
/// The whole placeholder carries one localized loading label; the shapes
/// themselves are excluded from semantics. There is no looping shimmer:
/// placeholders fade in once with [SadaMotion.standard] and are static
/// under Reduce Motion and high contrast.
class SadaSkeletonBox extends StatelessWidget {
  const SadaSkeletonBox({
    this.width,
    this.height = Space.lg,
    this.shape = SadaShapes.small,
    super.key,
  });

  final double? width;
  final double height;
  final OutlinedBorder shape;

  @override
  Widget build(BuildContext context) {
    final box = DecoratedBox(
      decoration: ShapeDecoration(
        color: context.colors.surfaceContainerHigh,
        shape: shape,
      ),
      child: SizedBox(width: width, height: height),
    );
    return ExcludeSemantics(child: box);
  }
}

Widget _skeletonSemantics(
  BuildContext context,
  String? semanticsLabel,
  Widget child,
) {
  if (semanticsLabel == '') return ExcludeSemantics(child: child);
  final label = semanticsLabel ?? context.l.loading;
  final reduceMotion =
      SadaMotion.shouldReduceMotion(context) ||
      MediaQuery.highContrastOf(context);
  return Semantics(
    label: label,
    excludeSemantics: true,
    child: reduceMotion
        ? child
        : TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: SadaMotion.standard,
            curve: SadaMotion.effectsCurve,
            builder: (context, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: child,
          ),
  );
}

/// One list-row placeholder: avatar circle plus title/subtitle lines.
/// Line heights follow the system text scaler so large-text layouts keep
/// roughly the loaded row height.
class SadaRowSkeleton extends StatelessWidget {
  const SadaRowSkeleton({
    this.semanticsLabel,
    this.showAvatar = true,
    super.key,
  });

  final String? semanticsLabel;
  final bool showAvatar;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return _skeletonSemantics(
      context,
      semanticsLabel,
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.md,
          vertical: Space.md,
        ),
        child: Row(
          children: [
            if (showAvatar) ...[
              const SadaSkeletonBox(
                width: Space.xxxxl,
                height: Space.xxxxl,
                shape: CircleBorder(),
              ),
              const SizedBox(width: Space.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.55,
                    child: SadaSkeletonBox(height: scaler.scale(16)),
                  ),
                  const SizedBox(height: Space.sm),
                  FractionallySizedBox(
                    widthFactor: 0.8,
                    child: SadaSkeletonBox(height: scaler.scale(12)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One card placeholder (room/people cards): title, two supporting lines
/// and a pill-shaped action placeholder on a tonal surface.
class SadaCardSkeleton extends StatelessWidget {
  const SadaCardSkeleton({this.semanticsLabel, super.key});

  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return _skeletonSemantics(
      context,
      semanticsLabel,
      DecoratedBox(
        decoration: ShapeDecoration(
          color: context.colors.surfaceContainer,
          shape: SadaShapes.surface,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Space.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FractionallySizedBox(
                widthFactor: 0.7,
                child: SadaSkeletonBox(height: scaler.scale(20)),
              ),
              const SizedBox(height: Space.md),
              FractionallySizedBox(
                widthFactor: 0.9,
                child: SadaSkeletonBox(height: scaler.scale(14)),
              ),
              const SizedBox(height: Space.sm),
              FractionallySizedBox(
                widthFactor: 0.45,
                child: SadaSkeletonBox(height: scaler.scale(14)),
              ),
              const SizedBox(height: Space.lg),
              SadaSkeletonBox(
                width: 112,
                height: Space.xxxxl,
                shape: SadaShapes.pill,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short stack of row placeholders for a primary tab's first load.
/// Only the first row announces loading; the rest are decorative repeats.
class SadaListSkeleton extends StatelessWidget {
  const SadaListSkeleton({
    this.rows = 5,
    this.semanticsLabel,
    this.showAvatar = true,
    super.key,
  });

  final int rows;
  final String? semanticsLabel;
  final bool showAvatar;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < rows; i++)
        SadaRowSkeleton(
          semanticsLabel: i == 0 ? semanticsLabel : '',
          showAvatar: showAvatar,
        ),
    ],
  );
}
