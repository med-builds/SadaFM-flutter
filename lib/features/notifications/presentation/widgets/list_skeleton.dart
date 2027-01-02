import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';

/// First-load placeholder rows for the Alerts/Chats tabs, shaped like the
/// list they precede. Static (no shimmer) so reduced-motion and large-text
/// layouts stay calm; the loading semantics label carries the state.
class ListSkeleton extends StatelessWidget {
  const ListSkeleton({this.rows = 6, super.key});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final tone = context.colors.surfaceContainerHigh;
    Widget bar(double width, double height) => Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: tone,
        borderRadius: BorderRadius.circular(Space.xs),
      ),
    );
    return Semantics(
      label: context.l.loading,
      child: ExcludeSemantics(
        child: Column(
          children: [
            for (var i = 0; i < rows; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: Space.xs),
                child: Card.filled(
                  margin: EdgeInsets.zero,
                  color: context.colors.surfaceContainerLow,
                  shape: SadaShapes.large,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.sm,
                      vertical: Space.sm,
                    ),
                    child: Row(
                      spacing: Space.sm,
                      children: [
                        CircleAvatar(radius: 22, backgroundColor: tone),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: Space.xs,
                            children: [bar(140, 14), bar(double.infinity, 12)],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
