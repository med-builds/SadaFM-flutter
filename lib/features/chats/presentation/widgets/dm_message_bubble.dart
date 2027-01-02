import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_room_share_card.dart';

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:sadafm_mobile/features/chats/presentation/widgets/chat_bubble_frame.dart';
import 'package:sadafm_mobile/design_system/language_correction_card.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/design_system/message_actions.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/reaction_feedback.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/chats/models/dm_models.dart';
import 'package:sadafm_mobile/features/chats/presentation/widgets/dm_voice_note.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_availability_provider.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

enum DmMessageAction {
  reply,
  copy,
  correct,
  edit,
  removeSelf,
  removeEveryone,
  report,
}

class DmMessageBubble extends StatefulWidget {
  const DmMessageBubble({
    required this.message,
    required this.own,
    required this.active,
    this.onAction,
    this.allowSwipeReply = true,
    this.onReplyTap,
    this.onReaction,
    this.selectedReaction,
    this.highlighted = false,
    this.connectedBefore = false,
    this.connectedAfter = false,
    this.seen = false,
    this.invitationScope,
    this.onPrioritizeInvitation,
    this.replyBlockedReason,
    this.correctBlockedReason,
    super.key,
  });
  final DmMessage message;
  final String? invitationScope;
  final ValueChanged<String>? onPrioritizeInvitation;
  final bool own, active, allowSwipeReply;
  final ValueChanged<DmMessageAction>? onAction;
  final VoidCallback? onReplyTap;
  final ValueChanged<String>? onReaction;
  final String? selectedReaction;
  final bool highlighted, connectedBefore, connectedAfter, seen;

  /// Why Reply/Correct are currently unavailable (draft in progress etc.).
  /// The actions stay visible, disabled, with this reason instead of
  /// silently disappearing or doing nothing.
  final String? replyBlockedReason, correctBlockedReason;

  @override
  State<DmMessageBubble> createState() => _DmMessageBubbleState();
}

class _DmMessageBubbleState extends State<DmMessageBubble> {
  Future<void> _openActions(BuildContext context) async {
    final message = widget.message;
    final own = widget.own;
    final active = widget.active;
    final onAction = widget.onAction;
    if (message.deleted || onAction == null) return;

    MessageMenuAction item(
      DmMessageAction action,
      String label,
      IconData icon, {
      Color? color,
    }) => (
      label: label,
      icon: icon,
      color: color,
      onTap: () {
        if (!mounted ||
            widget.message.id != message.id ||
            widget.message.deleted ||
            widget.active != active ||
            widget.own != own) {
          return;
        }
        widget.onAction?.call(action);
      },
    );

    unawaited(HapticFeedback.lightImpact());
    await showMessageActions(
      context: context,
      own: own,
      preview: MessageActionPreview(
        text: message.readableText ?? context.l.message,
        own: own,
      ),
      selectedReaction: widget.selectedReaction,
      onReact: !active || widget.onReaction == null
          ? null
          : (emoji) {
              if (!mounted ||
                  !widget.active ||
                  widget.message.deleted ||
                  widget.message.id != message.id) {
                return;
              }
              HapticFeedback.selectionClick();
              widget.onReaction?.call(emoji);
            },
      primaryActions: [
        _maybeDisabled(
          context,
          DmMessageAction.reply,
          context.l.reply,
          Icons.reply,
          !active ? context.l.dmUnavailableReason : widget.replyBlockedReason,
          item,
        ),
        if (message.readableText != null)
          item(DmMessageAction.copy, context.l.dmCopy, Icons.copy_outlined),
        _maybeDisabled(
          context,
          DmMessageAction.correct,
          context.l.suggestCorrection,
          Icons.spellcheck,
          !active
              ? context.l.dmUnavailableReason
              : own
              ? context.l.dmCorrectUnavailableOwn
              : message.kind != 'TEXT'
              ? context.l.dmCorrectUnavailableKind
              : widget.correctBlockedReason,
          item,
          color: context.colors.tertiary,
        ),
        if (active &&
            own &&
            (message.kind == 'TEXT' || message.linkedCorrection))
          item(DmMessageAction.edit, context.l.dmEdit, Icons.edit_outlined),
      ],
      secondaryActions: [
        if (!own)
          item(DmMessageAction.report, context.l.dmReport, Icons.flag_outlined),
        item(
          DmMessageAction.removeSelf,
          context.l.dmDeleteForMe,
          Icons.delete_outline,
          color: context.colors.error,
        ),
        if (own && active)
          item(
            DmMessageAction.removeEveryone,
            context.l.dmDeleteEveryone,
            Icons.delete_forever_outlined,
            color: context.colors.error,
          ),
      ],
    );
  }

  /// Enabled action, or a visibly disabled one whose tap explains why.
  /// (The shared menu has no disabled state, so the reason rides in the
  /// label and a snackbar instead of the action silently vanishing.)
  MessageMenuAction _maybeDisabled(
    BuildContext context,
    DmMessageAction action,
    String label,
    IconData icon,
    String? reason,
    MessageMenuAction Function(
      DmMessageAction,
      String,
      IconData, {
      Color? color,
    })
    item, {
    Color? color,
  }) {
    if (reason == null) return item(action, label, icon, color: color);
    final message = context.l.dmActionUnavailableReason(label, reason);
    return (
      label: message,
      icon: icon,
      color: context.colors.onSurfaceVariant,
      onTap: () {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final message = widget.message;
    final own = widget.own;
    final active = widget.active;
    final onAction = widget.onAction;
    final timestamp = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(message.createdAt.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final reply = message.reply;
    final gif = Uri.tryParse(message.mediaUrl ?? '');
    final allowedGif =
        gif != null &&
        gif.scheme == 'https' &&
        gif.userInfo.isEmpty &&
        [
          'media.klipy.com',
          'cdn.klipy.com',
          'static.klipy.com',
        ].contains(gif.host);
    final hasActions = !message.deleted && onAction != null;
    final hasGif = !message.deleted && message.kind == 'GIF' && allowedGif;
    final seen = widget.seen && own && active && !message.deleted;
    final time = [
      if (message.edited) context.l.dmEdited,
      timestamp,
      if (seen) context.l.dmSeen,
    ].join(' · ');
    final body = message.body ?? context.l.message;
    return ChatBubbleFrame(
      own: own,
      highlighted: widget.highlighted,
      connectedBefore: widget.connectedBefore,
      connectedAfter: widget.connectedAfter,
      transparentMedia: hasGif,
      accent: message.invitation != null && !message.deleted
          ? SadaAccent.coral
          : null,
      maxBubbleWidth:
          message.invitation != null &&
              !message.deleted &&
              !SadaLayout.stacksForLargeText(context, at: 16)
          ? 300
          : 520,
      onLongPress: hasActions ? () => _openActions(context) : null,
      // No visible per-message More button: long-press opens the menu, and
      // assistive tech gets the same action as a custom semantics action.
      customSemanticsActions: hasActions
          ? {
              CustomSemanticsAction(label: context.l.moreActions): () =>
                  _openActions(context),
            }
          : null,
      onSwipeReply:
          hasActions &&
              active &&
              widget.allowSwipeReply &&
              message.kind != 'VOICE_NOTE'
          ? () => onAction(DmMessageAction.reply)
          : null,
      footer: !message.deleted
          ? SadaReactionFeedback(
              selected: widget.selectedReaction,
              builder: (context, scale) {
                final counts = <String, int>{};
                for (final entry in message.reactions) {
                  counts.update(
                    entry.emoji,
                    (count) => count + 1,
                    ifAbsent: () => 1,
                  );
                }
                if (counts.isEmpty) return const SizedBox.shrink();
                final react = active ? widget.onReaction : null;
                return Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Wrap(
                    spacing: Space.xs,
                    children: [
                      for (final entry in counts.entries)
                        SadaReactionChip(
                          key: ValueKey(entry.key),
                          emoji: entry.key,
                          count: entry.value,
                          selected: entry.key == widget.selectedReaction,
                          scale: scale,
                          onPressed: react == null
                              ? null
                              : () => react(entry.key),
                        ),
                    ],
                  ),
                );
              },
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!message.deleted && reply != null) ...[
            ChatReplyQuote(
              text: reply.deleted
                  ? context.l.dmDeleted
                  : reply.snippet ?? context.l.message,
              onTap: reply.deleted ? null : widget.onReplyTap,
            ),
            const SizedBox(height: Space.xs),
          ],
          if (message.deleted)
            Text(
              context.l.dmDeleted,
              style: const TextStyle(fontStyle: FontStyle.italic),
            )
          else if (message.invitation case final invite?)
            _InvitationCard(
              invitation: invite,
              scope: widget.invitationScope,
              onPrioritize: widget.onPrioritizeInvitation,
            )
          else if (hasGif)
            _DmGif(url: gif.toString())
          else if (message.kind == 'VOICE_NOTE')
            DmVoiceMessage(message)
          else if (message.kind == 'CORRECTION' &&
              message.body != null &&
              message.correctedBody != null)
            LanguageCorrectionCard(
              original: message.body!,
              corrected: message.correctedBody!,
              eventAt: message.createdAt,
            )
          else if (message.kind == 'CORRECTION') ...[
            Text(context.l.dmCorrection, style: context.text.labelMedium),
            if (message.body case final original?)
              Text(
                original,
                style: const TextStyle(decoration: TextDecoration.lineThrough),
              ),
            if (message.correctedBody case final corrected?) Text(corrected),
          ] else
            Text(
              body,
              semanticsLabel: widget.connectedAfter && !seen
                  ? '$body, $time'
                  : null,
              textDirection: Bidi.detectRtlDirectionality(body)
                  ? TextDirection.rtl
                  : TextDirection.ltr,
            ),
          if (message.kind == 'CORRECTION' && !own) ...[
            const SizedBox(height: Space.xs),
            Text(
              context.l.dmCorrectionNoResolution,
              style: context.text.bodySmall?.copyWith(
                color: context.colors.onSurfaceVariant,
              ),
            ),
          ],
          if (!widget.connectedAfter || seen) ...[
            const SizedBox(height: Space.xs),
            Text(time, style: context.text.labelSmall),
          ],
        ],
      ),
    );
  }
}

/// Room presence comes only from the shared exact-ID subscription. Unknown
/// and unavailable do not grant Join, and unavailable never reveals why.
class _InvitationCard extends ConsumerWidget {
  const _InvitationCard({
    required this.invitation,
    required this.scope,
    this.onPrioritize,
  });
  final DmInvitation invitation;
  final String? scope;
  final ValueChanged<String>? onPrioritize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final roomId = invitation.roomId.toLowerCase();
    final subscribed = scope != null && scope!.split(',').contains(roomId);
    final status = subscribed
        ? ref.watch(
            roomAvailabilityProvider(scope!).select(
              (state) =>
                  state.isLoading || state.hasError || state.asData == null
                  ? (live: null, loading: state.isLoading)
                  : (
                      live: state.asData!.value.contains(roomId),
                      loading: false,
                    ),
            ),
          )
        : (live: null, loading: false);
    final live = status.live;
    return ChatRoomInvitationCard(
      title: invitation.title,
      metadata: languageLabel(context, invitation.targetLanguage),
      live: live,
      onJoin: live == true
          ? () => context.push('/room/${Uri.encodeComponent(roomId)}')
          : null,
      onCheck:
          live == null &&
              !status.loading &&
              validAvailabilityRoomId(roomId) &&
              (subscribed || onPrioritize != null)
          ? () {
              if (subscribed) {
                ref.invalidate(roomAvailabilityProvider(scope!));
              } else {
                onPrioritize?.call(roomId);
              }
            }
          : null,
    );
  }
}

/// Animated GIF, except under reduced motion
/// ([MediaQuery.disableAnimationsOf] / reduce-motion, via
/// [SadaMotion.shouldReduceMotion]): there it rests on its first frame
/// with a play button, and only animates after an explicit tap.
class _DmGif extends StatefulWidget {
  const _DmGif({required this.url});
  final String url;
  @override
  State<_DmGif> createState() => _DmGifState();
}

class _DmGifState extends State<_DmGif> {
  var _playing = false;

  @override
  void didUpdateWidget(_DmGif oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _playing = false;
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    final animated = Image.network(
      widget.url,
      width: 180,
      fit: BoxFit.contain,
      semanticLabel: context.l.gif,
      errorBuilder: (_, _, _) => Text(context.l.gif),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(Space.sm),
      child: !reduceMotion || _playing
          ? animated
          : Stack(
              alignment: Alignment.center,
              children: [
                _FirstFrame(url: widget.url, label: context.l.gif),
                IconButton.filledTonal(
                  key: const ValueKey('dm-gif-play'),
                  tooltip: context.l.gif,
                  onPressed: () => setState(() => _playing = true),
                  icon: const Icon(Icons.play_arrow),
                ),
              ],
            ),
    );
  }
}

/// First frame only: capture the stream's first [ImageInfo], stop
/// listening, and paint that still. Later frames are never decoded here.
class _FirstFrame extends StatefulWidget {
  const _FirstFrame({required this.url, required this.label});
  final String url, label;
  @override
  State<_FirstFrame> createState() => _FirstFrameState();
}

class _FirstFrameState extends State<_FirstFrame> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _frame;
  var _failed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null) _resolve();
  }

  @override
  void didUpdateWidget(_FirstFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      _detach();
      _frame?.dispose();
      _frame = null;
      _failed = false;
      _resolve();
    }
  }

  void _resolve() {
    final stream = NetworkImage(widget.url)
        .resolve(createLocalImageConfiguration(context));
    final listener = ImageStreamListener(
      (info, _) {
        if (_frame != null) return;
        _frame = info.image.clone();
        _detach();
        if (mounted) setState(() {});
      },
      onError: (_, _) {
        _detach();
        if (mounted) setState(() => _failed = true);
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _detach() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _detach();
    _frame?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return Text(widget.label);
    final frame = _frame;
    if (frame == null) {
      return const SizedBox(
        width: 180,
        height: 135,
        child: Center(child: SadaLoadingIndicator()),
      );
    }
    return Semantics(
      image: true,
      label: widget.label,
      child: RawImage(image: frame, width: 180, fit: BoxFit.contain),
    );
  }
}
