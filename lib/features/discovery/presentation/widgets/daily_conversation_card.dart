import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/discovery/models/daily_conversation_prompt.dart';
import 'package:sadafm_mobile/features/profile/models/daily_discovery.dart';

/// Quiet-state one-line prompt: topic, another-idea icon, Start a room.
/// Shown only when no rooms are live; browsing an idea never starts a
/// voice session.
class DailyConversationCard extends StatelessWidget {
  const DailyConversationCard({
    required this.prompt,
    required this.onStartRoom,
    required this.onRotatePrompt,
    super.key,
  });

  final DailyConversationPrompt prompt;
  final VoidCallback onStartRoom;
  final VoidCallback onRotatePrompt;

  @override
  Widget build(BuildContext context) {
    final kind = prompt.discoveryCard?.kind;
    final colors = context.colors;
    const accent = SadaAccent.dailyBlue;
    final tone = accent.colors(colors);
    final ink = colors.onSurface;
    final largeText = SadaLayout.stacksForLargeText(context, at: 14);
    return Card.filled(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: tone.container,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
      ),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(gradient: accent.wash(context)),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            Space.md,
            Space.sm,
            Space.sm,
            Space.sm,
          ),
          child: LayoutBuilder(
            builder: (context, bounds) {
              // One line where it fits; at narrow widths / large text the
              // Start action stacks below instead of overflowing.
              final stackActions = bounds.maxWidth < 380 || largeText;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ExcludeSemantics(
                        child: Icon(
                          switch (kind) {
                            DailyDiscoveryCardKind.activity =>
                              Icons.extension_outlined,
                            DailyDiscoveryCardKind.expression =>
                              Icons.translate,
                            _ => Icons.chat_bubble_outline,
                          },
                          size: Space.page,
                          color: tone.onContainer,
                        ),
                      ),
                      const SizedBox(width: Space.sm),
                      Expanded(
                        // Only the changing headline moves; the controls never
                        // fade. Height glides so a longer idea does not push
                        // them in one jump.
                        child: AnimatedSize(
                          duration: SadaMotion.duration(
                            context,
                            SadaMotion.emphasized,
                          ),
                          curve: SadaMotion.emphasizedDecelerate,
                          alignment: AlignmentDirectional.centerStart,
                          child: AnimatedSwitcher(
                            duration: SadaMotion.duration(
                              context,
                              SadaMotion.emphasized,
                            ),
                            switchInCurve: SadaMotion.emphasizedDecelerate,
                            switchOutCurve: SadaMotion.emphasizedAccelerate,
                            layoutBuilder: (current, previous) => Stack(
                              alignment: AlignmentDirectional.centerStart,
                              children: [...previous, ?current],
                            ),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween<Offset>(
                                      begin: const Offset(0, 0.18),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: Semantics(
                              key: ValueKey(prompt.topic),
                              header: true,
                              liveRegion: true,
                              label: prompt.topic,
                              child: ExcludeSemantics(
                                child: Text(
                                  prompt.topic,
                                  maxLines: largeText ? 3 : 1,
                                  overflow: TextOverflow.ellipsis,
                                  textDirection:
                                      Bidi.detectRtlDirectionality(prompt.topic)
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  style: context.text.titleSmall?.copyWith(
                                    color: ink,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: Space.xs),
                      IconButton(
                        key: const ValueKey('rooms-banner-another-idea'),
                        tooltip: context.l.anotherConversationIdea,
                        onPressed: onRotatePrompt,
                        constraints: const BoxConstraints(
                          minWidth: Space.xxxxl,
                          minHeight: Space.xxxxl,
                        ),
                        icon: const Icon(Icons.refresh),
                      ),
                      if (!stackActions)
                        FilledButton(
                          onPressed: onStartRoom,
                          child: Text(context.l.startARoom),
                        ),
                    ],
                  ),
                  if (stackActions)
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: FilledButton(
                        onPressed: onStartRoom,
                        child: Text(context.l.startARoom),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
