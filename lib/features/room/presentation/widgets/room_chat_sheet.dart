import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../../core/theme/sada_colors.dart';
import '../../../rooms/models/voice_room_models.dart';
import '../../models/live_room_models.dart';
import '../providers/live_room_controller.dart';

/// Modal bottom sheet for live room chat comments, reactions, pinning, chat mute, and topic editing.
final class RoomChatSheet extends ConsumerStatefulWidget {
  const RoomChatSheet({super.key});

  @override
  ConsumerState<RoomChatSheet> createState() => _RoomChatSheetState();
}

final class _RoomChatSheetState extends ConsumerState<RoomChatSheet> {
  final _composer = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _composer.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _composer.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await ref.read(liveRoomControllerProvider.notifier).postComment(text);
      _composer.clear();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't send message.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _runChatAction(
    Future<void> Function() action,
    String fallback,
  ) async {
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, fallback);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _editTopicDialog(String? currentTopic) async {
    final controller = TextEditingController(text: currentTopic ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Room topic'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            hintText: 'Pin a discussion topic…',
          ),
        ),
        actions: [
          if (currentTopic != null && currentTopic.isNotEmpty)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(''),
              child: const Text('Clear'),
            ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (result == null) return;
    await _runChatAction(
      () => result.trim().isEmpty
          ? ref.read(liveRoomControllerProvider.notifier).clearTopic()
          : ref.read(liveRoomControllerProvider.notifier).updateTopic(result),
      "Couldn't update topic.",
    );
  }

  Future<void> _openCommentActions(
    RoomComment comment,
    LiveRoomUiState roomState,
    String? myUserId,
  ) async {
    final canDelete = roomState.canModerate || comment.authorId == myUserId;
    final authorMuted =
        roomState.snapshot?.chatMutedUsers.contains(comment.authorId) ?? false;
    final currentMine =
        roomState.snapshot?.commentReactions[comment.id]?.mine;
    const quickReactions = [
      BackendReaction.thumbsUp,
      BackendReaction.heart,
      BackendReaction.laugh,
      BackendReaction.clap,
      BackendReaction.fire,
    ];

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final r in quickReactions)
                    ChoiceChip(
                      label: Text(r.emoji),
                      selected: currentMine == r.code,
                      onSelected: (_) {
                        Navigator.of(sheetContext).pop();
                        unawaited(
                          _runChatAction(
                            () => ref
                                .read(liveRoomControllerProvider.notifier)
                                .toggleCommentReaction(comment.id, r),
                            "Couldn't update reaction.",
                          ),
                        );
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.translate_outlined),
                title: const Text('Translate comment'),
                onTap: () async {
                  Navigator.of(sheetContext).pop();
                  final localeCode = Localizations.localeOf(context).languageCode;
                  await _runChatAction(() async {
                    final translated = await ref
                        .read(liveRoomControllerProvider.notifier)
                        .translateComment(
                          comment.id,
                          targetLanguage: localeCode,
                        );
                    if (!mounted) return;
                    final text = (translated != null && translated.isNotEmpty)
                        ? translated
                        : 'Translation unavailable.';
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(text)),
                    );
                  }, "Couldn't translate comment.");
                },
              ),
              if (comment.correctedContent != null &&
                  comment.correctedContent!.isNotEmpty) ...[
                ListTile(
                  leading: const Icon(Icons.check_circle_outline),
                  title: const Text('Accept correction'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      _runChatAction(
                        () => ref
                            .read(liveRoomControllerProvider.notifier)
                            .resolveCorrection(comment.id, 'ACCEPTED'),
                        "Couldn't accept correction.",
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.cancel_outlined),
                  title: const Text('Dismiss correction'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      _runChatAction(
                        () => ref
                            .read(liveRoomControllerProvider.notifier)
                            .resolveCorrection(comment.id, 'DECLINED'),
                        "Couldn't dismiss correction.",
                      ),
                    );
                  },
                ),
              ],
              if (roomState.canModerate) ...[
                ListTile(
                  leading: Icon(
                    comment.isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                  ),
                  title: Text(comment.isPinned ? 'Unpin comment' : 'Pin comment'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      _runChatAction(
                        () => ref
                            .read(liveRoomControllerProvider.notifier)
                            .togglePinComment(comment),
                        "Couldn't update pin.",
                      ),
                    );
                  },
                ),
                if (comment.authorId != myUserId)
                  ListTile(
                    leading: Icon(
                      authorMuted
                          ? Icons.volume_up_outlined
                          : Icons.speaker_notes_off_outlined,
                    ),
                    title: Text(
                      authorMuted
                          ? 'Unmute user in chat'
                          : 'Mute user in chat',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(
                        _runChatAction(
                          () => ref
                              .read(liveRoomControllerProvider.notifier)
                              .toggleChatUserMute(comment.authorId),
                          "Couldn't update chat mute.",
                        ),
                      );
                    },
                  ),
              ],
              if (canDelete)
                ListTile(
                  leading: Icon(
                    Icons.delete_outline,
                    color: Theme.of(sheetContext).colorScheme.error,
                  ),
                  title: Text(
                    'Delete comment',
                    style: TextStyle(
                      color: Theme.of(sheetContext).colorScheme.error,
                    ),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(
                      _runChatAction(
                        () => ref
                            .read(liveRoomControllerProvider.notifier)
                            .deleteComment(comment.id),
                        "Couldn't delete comment.",
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final roomState = ref.watch(liveRoomControllerProvider);
    final myUserId = ref.watch(authSessionProvider).userId;
    final snapshot = roomState.snapshot;
    final comments = snapshot?.comments ?? const <RoomComment>[];
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final iAmChatMuted = (snapshot?.chatMuted == true) ||
        (myUserId != null &&
            (snapshot?.chatMutedUsers.contains(myUserId) ?? false));

    return Padding(
      padding: EdgeInsetsDirectional.only(bottom: bottomInset),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        builder: (context, scrollController) {
          return SafeArea(
            top: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Text('Room chat', style: textTheme.titleMedium),
                      const SizedBox(width: 8),
                      Text(
                        '${comments.length}',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      if (roomState.canModerate)
                        TextButton.icon(
                          onPressed: () =>
                              unawaited(_editTopicDialog(snapshot?.topic)),
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: Text(
                            snapshot?.topic != null &&
                                    snapshot!.topic!.isNotEmpty
                                ? 'Topic'
                                : 'Set topic',
                          ),
                        ),
                    ],
                  ),
                ),
                if (snapshot?.topic != null && snapshot!.topic!.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Card.filled(
                      color: scheme.secondaryContainer,
                      child: ListTile(
                        dense: true,
                        leading: Icon(
                          Icons.push_pin_outlined,
                          size: 18,
                          color: scheme.onSecondaryContainer,
                        ),
                        title: Text(
                          snapshot.topic!,
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: comments.isEmpty
                      ? Center(
                          child: Text(
                            'No messages yet. Say hello!',
                            style: textTheme.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: scrollController,
                          reverse: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          itemCount: comments.length,
                          itemBuilder: (context, index) {
                            final comment =
                                comments[comments.length - 1 - index];
                            final author =
                                roomState.authorLabel(comment.authorId);
                            final tally =
                                snapshot?.commentReactions[comment.id];

                            return InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onLongPress: () => unawaited(
                                _openCommentActions(
                                  comment,
                                  roomState,
                                  myUserId,
                                ),
                              ),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    CircleAvatar(
                                      radius: 14,
                                      backgroundColor: scheme.primaryContainer,
                                      child: Text(
                                        author.isNotEmpty
                                            ? author[0].toUpperCase()
                                            : '?',
                                        style: textTheme.labelSmall?.copyWith(
                                          color: scheme.onPrimaryContainer,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                author,
                                                style: textTheme.labelMedium
                                                    ?.copyWith(
                                                  color:
                                                      scheme.onSurfaceVariant,
                                                ),
                                              ),
                                              if (comment.isPinned) ...[
                                                const SizedBox(width: 4),
                                                Icon(
                                                  Icons.push_pin,
                                                  size: 12,
                                                  color: scheme.primary,
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            comment.content,
                                            style: textTheme.bodyMedium,
                                          ),
                                          if (comment.correctedContent !=
                                                  null &&
                                              comment.correctedContent!
                                                  .isNotEmpty)
                                            Padding(
                                              padding:
                                                  const EdgeInsetsDirectional
                                                      .only(top: 4),
                                              child: Text(
                                                'Correction: ${comment.correctedContent}',
                                                style: textTheme.bodySmall
                                                    ?.copyWith(
                                                  color: context
                                                      .sadaColors.positive,
                                                ),
                                              ),
                                            ),
                                          if (tally != null &&
                                              tally.counts.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Wrap(
                                              spacing: 4,
                                              runSpacing: 4,
                                              children: [
                                                for (final entry
                                                    in tally.counts.entries)
                                                  _ReactionCountChip(
                                                    code: entry.key,
                                                    count: entry.value,
                                                    selected: tally.mine ==
                                                        entry.key,
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Comment actions',
                                      iconSize: 18,
                                      icon: const Icon(Icons.more_horiz),
                                      onPressed: () => unawaited(
                                        _openCommentActions(
                                          comment,
                                          roomState,
                                          myUserId,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 12, 12),
                  child: iAmChatMuted
                      ? Text(
                          'Chat is muted for you by the host.',
                          style: textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _composer,
                                textInputAction: TextInputAction.send,
                                maxLines: 3,
                                minLines: 1,
                                decoration: const InputDecoration(
                                  hintText: 'Write a comment…',
                                  isDense: true,
                                ),
                                onSubmitted: (_) => unawaited(_send()),
                              ),
                            ),
                            const SizedBox(width: 8),
                            IconButton.filled(
                              tooltip: 'Send comment',
                              onPressed: _sending ? null : _send,
                              icon: const Icon(Icons.send),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

final class _ReactionCountChip extends StatelessWidget {
  const _ReactionCountChip({
    required this.code,
    required this.count,
    required this.selected,
  });

  final String code;
  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final match = BackendReaction.values.where((r) => r.code == code);
    final emoji = match.isNotEmpty ? match.first.emoji : code;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: selected
            ? scheme.primaryContainer
            : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$emoji $count',
        style: Theme.of(context).textTheme.labelSmall,
      ),
    );
  }
}

