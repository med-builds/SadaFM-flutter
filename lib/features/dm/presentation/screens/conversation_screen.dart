import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/auth/dpop_auth_service.dart';
import '../../../../core/http/api_error.dart';
import '../../../../l10n/app_localizations.dart';
import '../../data/dm_api.dart';
import '../../models/dm_models.dart';
import '../providers/dm_sync_controller.dart';
import '../providers/dm_voice_player_controller.dart';
import '../providers/dm_voice_recorder_controller.dart';
import '../widgets/dm_voice_widgets.dart';

/// M3 Expressive DM thread screen with reversed list, older-page cursor pagination,
/// swipe-to-reply, Jump-to-latest pill, PENDING_REQUEST banner, and in-app reporting.
final class ConversationScreen extends ConsumerStatefulWidget {
  const ConversationScreen({required this.conversationId, super.key});

  final String conversationId;

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

final class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  final _composerController = TextEditingController();
  final _scrollController = ScrollController();

  DmMessage? _replyTarget;
  bool _sending = false;
  bool _decidingRequest = false;
  bool _showJumpToLatest = false;

  late final DmSyncController _dmSyncNotifier;
  late final DmVoiceRecorderController _voiceRecorderNotifier;
  late final DmVoicePlayerController _voicePlayerNotifier;

  @override
  void initState() {
    super.initState();
    _dmSyncNotifier = ref.read(dmSyncControllerProvider.notifier);
    _voiceRecorderNotifier = ref.read(dmVoiceRecorderProvider.notifier);
    _voicePlayerNotifier = ref.read(dmVoicePlayerProvider.notifier);
    _scrollController.addListener(_onScroll);
    unawaited(Future.microtask(() {
      return _dmSyncNotifier.openThread(widget.conversationId);
    }));
  }

  @override
  void didUpdateWidget(covariant ConversationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationId != widget.conversationId) {
      unawaited(_voiceRecorderNotifier.cancel());
      unawaited(_voicePlayerNotifier.pause());
      setState(() {
        _replyTarget = null;
        _showJumpToLatest = false;
      });
      unawaited(_dmSyncNotifier.openThread(widget.conversationId));
    }
  }

  @override
  void dispose() {
    unawaited(_voiceRecorderNotifier.cancel());
    unawaited(_voicePlayerNotifier.pause());
    _dmSyncNotifier.clearActiveThread(widget.conversationId);
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    _composerController.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pos = _scrollController.position;

    final shouldShowJump = pos.pixels > 300;
    if (shouldShowJump != _showJumpToLatest) {
      setState(() => _showJumpToLatest = shouldShowJump);
    }

    if (pos.pixels >= pos.maxScrollExtent - 200) {
      unawaited(ref.read(dmSyncControllerProvider.notifier).loadOlderMessages());
    }
  }

  void _jumpToLatest() {
    if (!_scrollController.hasClients) return;
    HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(0);
    } else {
      unawaited(_scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      ));
    }
  }

  String _generateClientMsgId() {
    final rand = Random.secure();
    final bytes = List<int>.generate(12, (_) => rand.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> _sendText() async {
    final text = _composerController.text.trim();
    if (text.isEmpty || _sending) return;

    HapticFeedback.lightImpact();
    setState(() => _sending = true);
    try {
      await ref.read(dmApiProvider).send(
            widget.conversationId,
            DmSendText(
              clientMsgId: _generateClientMsgId(),
              body: text,
              replyToMessageId: _replyTarget?.id,
            ),
          );
      _composerController.clear();
      if (mounted) setState(() => _replyTarget = null);
      await ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread();
      _jumpToLatest();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't send message.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _handleRequestDecision({required bool accept}) async {
    if (_decidingRequest) return;
    HapticFeedback.mediumImpact();
    setState(() => _decidingRequest = true);
    try {
      await ref
          .read(dmSyncControllerProvider.notifier)
          .decideRequest(accept: accept);
      if (!accept && mounted) {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/chats');
        }
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(
        error,
        accept ? "Couldn't accept request." : "Couldn't decline request.",
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    } finally {
      if (mounted) setState(() => _decidingRequest = false);
    }
  }

  Future<void> _openMessageActions(DmMessage message) async {
    HapticFeedback.mediumImpact();
    final myUserId = ref.read(authSessionProvider).userId;
    final isMine = myUserId != null && message.senderId == myUserId;
    const quickEmojis = ['👍', '❤️', '😂', '😮', '🙏'];
    String? myEmoji;
    for (final r in message.reactions) {
      if (r.userId == myUserId) {
        myEmoji = r.emoji;
        break;
      }
    }

    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!message.deleted) ...[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final emoji in quickEmojis)
                        ChoiceChip(
                          label: Text(emoji),
                          selected: myEmoji == emoji,
                          onSelected: (_) async {
                            Navigator.of(sheetContext).pop();
                            await _toggleReaction(
                              message.id,
                              myEmoji == emoji ? null : emoji,
                            );
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    leading: const Icon(Icons.reply),
                    title: Text(l10n.chatReply),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      setState(() => _replyTarget = message);
                    },
                  ),
                ],
                if (isMine && !message.deleted && message.kind == DmKind.text)
                  ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: Text(l10n.chatEditMessage),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await _editMessage(message);
                    },
                  ),
                if (!message.deleted) ...[
                  ListTile(
                    leading: const Icon(Icons.delete_outline),
                    title: Text(l10n.chatDeleteSelf),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await _deleteMessage(message.id, scope: 'SELF');
                    },
                  ),
                  if (isMine)
                    ListTile(
                      leading: Icon(
                        Icons.delete_forever_outlined,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      title: Text(
                        l10n.chatDeleteEveryone,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      onTap: () async {
                        Navigator.of(sheetContext).pop();
                        await _deleteMessage(message.id, scope: 'EVERYONE');
                      },
                    ),
                ],
                if (!isMine && !message.deleted)
                  ListTile(
                    leading: Icon(
                      Icons.flag_outlined,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: Text(
                      l10n.chatReportMessage,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    onTap: () async {
                      Navigator.of(sheetContext).pop();
                      await _reportMessage(message.id);
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _toggleReaction(String messageId, String? emoji) async {
    try {
      await ref.read(dmApiProvider).react(
            widget.conversationId,
            messageId: messageId,
            emoji: emoji,
          );
      await ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't update reaction.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _editMessage(DmMessage message) async {
    final controller = TextEditingController(text: message.body ?? '');
    final updated = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Edit message'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 1,
          maxLines: 4,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(hintText: 'Message…'),
        ),
        actions: [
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
    if (updated == null || updated.trim().isEmpty) return;
    try {
      await ref.read(dmApiProvider).editMessage(message.id, body: updated);
      await ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't edit message.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _deleteMessage(String messageId, {required String scope}) async {
    try {
      await ref.read(dmApiProvider).deleteMessage(messageId, scope: scope);
      await ref.read(dmSyncControllerProvider.notifier).syncActiveThreadAndUnread();
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't delete message.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  Future<void> _reportMessage(String messageId) async {
    final reason = await showModalBottomSheet<DmReportReason>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Report message',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                for (final r in DmReportReason.values)
                  ListTile(
                    title: Text(switch (r) {
                      DmReportReason.spam => 'Spam',
                      DmReportReason.harassment => 'Harassment',
                      DmReportReason.unsafeContent => 'Unsafe content',
                      DmReportReason.other => 'Other',
                    }),
                    onTap: () => Navigator.of(sheetContext).pop(r),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (reason == null) return;
    try {
      await ref.read(dmApiProvider).reportMessage(messageId, reason);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Report submitted.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't submit report.");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(failure.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      dmVoiceRecorderProvider.select((s) => s.error),
      (_, next) {
        if (next != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next)));
          ref.read(dmVoiceRecorderProvider.notifier).clearError();
        }
      },
    );
    ref.listen<String?>(
      dmVoicePlayerProvider.select((s) => s.error),
      (_, next) {
        if (next != null && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(next)));
        }
      },
    );

    final voiceRecorderActive =
        ref.watch(dmVoiceRecorderProvider.select((s) => s.isActive));
    final currentUserId = ref.watch(authSessionProvider.select((s) => s.userId));
    final syncing = ref.watch(dmSyncControllerProvider.select((s) => s.syncing));
    final loadingOlder =
        ref.watch(dmSyncControllerProvider.select((s) => s.loadingOlder));
    final isIncomingRequest =
        ref.watch(dmSyncControllerProvider.select((s) => s.isIncomingRequest));
    final canSendVoiceNote =
        ref.watch(dmSyncControllerProvider.select((s) => s.canSendVoiceNote));
    final loadError =
        ref.watch(dmSyncControllerProvider.select((s) => s.error));
    final messagesMap =
        ref.watch(dmSyncControllerProvider.select((s) => s.messagesById));

    final messages = messagesMap.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.chatTitle)),
      body: Column(
        children: [
          if (isIncomingRequest)
            _PendingRequestBanner(
              busy: _decidingRequest,
              onAccept: () => _handleRequestDecision(accept: true),
              onDecline: () => _handleRequestDecision(accept: false),
            ),
          Expanded(
            child: Stack(
              children: [
                if (syncing && messages.isEmpty)
                  const Center(child: CircularProgressIndicator())
                else if (loadError != null && messages.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(loadError, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.tonal(
                            onPressed: () => unawaited(
                              _dmSyncNotifier.openThread(widget.conversationId),
                            ),
                            child: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  ListView.builder(
                    controller: _scrollController,
                    reverse: true,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 12),
                    itemCount: messages.length + (loadingOlder ? 1 : 0),
                    itemBuilder: (context, index) {
                      if (index == messages.length) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        );
                      }
                      final msg = messages[index];
                      final isMine =
                          currentUserId != null && msg.senderId == currentUserId;
                      return _SwipeToReplyBubble(
                        message: msg,
                        isMine: isMine,
                        onSwipeReply: () {
                          HapticFeedback.selectionClick();
                          setState(() => _replyTarget = msg);
                        },
                        onLongPress: () => _openMessageActions(msg),
                        onTapRoomInvite: msg.invitation == null
                            ? null
                            : () =>
                                context.push('/room/${msg.invitation!.roomId}'),
                      );
                    },
                  ),
                if (_showJumpToLatest)
                  PositionedDirectional(
                    end: 16,
                    bottom: 12,
                    child: FilledButton.tonalIcon(
                      onPressed: _jumpToLatest,
                      icon: const Icon(Icons.arrow_downward),
                      label: Text(l10n.chatLatest),
                    ),
                  ),
              ],
            ),
          ),
          if (_replyTarget != null)
            Material(
              color: Theme.of(context).colorScheme.surfaceContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    const Icon(Icons.reply, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _replyTarget!.body ?? _replyTarget!.kind.wireValue,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cancel reply',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _replyTarget = null),
                    ),
                  ],
                ),
              ),
            ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 12, 12),
              child: voiceRecorderActive
                  ? DmVoiceRecorderDock(
                      conversationId: widget.conversationId,
                      replyToMessageId: _replyTarget?.id,
                      onSent: () {
                        if (mounted) setState(() => _replyTarget = null);
                        _jumpToLatest();
                      },
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        IconButton.filledTonal(
                          tooltip: canSendVoiceNote
                              ? 'Record voice note'
                              : 'Voice notes unlock after request is accepted',
                          onPressed: canSendVoiceNote
                              ? () {
                                  HapticFeedback.lightImpact();
                                  unawaited(
                                    ref
                                        .read(dmVoiceRecorderProvider.notifier)
                                        .startRecording(),
                                  );
                                }
                              : null,
                          icon: const Icon(Icons.mic_none),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _composerController,
                            minLines: 1,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _sendText(),
                            decoration: InputDecoration(
                              hintText: l10n.chatMessageHint,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton.filled(
                          tooltip: l10n.chatSendTooltip,
                          onPressed: _sending ? null : _sendText,
                          icon: _sending
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

final class _PendingRequestBanner extends StatelessWidget {
  const _PendingRequestBanner({
    required this.busy,
    required this.onAccept,
    required this.onDecline,
  });

  final bool busy;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Message request — accept to unlock voice notes and full chat.',
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(color: scheme.onSecondaryContainer),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: busy ? null : onAccept,
                  child: const Text('Accept'),
                ),
                OutlinedButton(
                  onPressed: busy ? null : onDecline,
                  child: const Text('Decline'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

final class _SwipeToReplyBubble extends StatelessWidget {
  const _SwipeToReplyBubble({
    required this.message,
    required this.isMine,
    required this.onSwipeReply,
    required this.onLongPress,
    this.onTapRoomInvite,
  });

  final DmMessage message;
  final bool isMine;
  final VoidCallback onSwipeReply;
  final VoidCallback onLongPress;
  final VoidCallback? onTapRoomInvite;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = isMine ? scheme.primaryContainer : scheme.surfaceContainerHigh;
    final fg = isMine ? scheme.onPrimaryContainer : scheme.onSurface;

    return Dismissible(
      key: ValueKey('swipe_${message.id}'),
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.18},
      confirmDismiss: (_) async {
        onSwipeReply();
        return false;
      },
      background: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12),
          child: Icon(Icons.reply, color: scheme.primary),
        ),
      ),
      child: Align(
        alignment: isMine
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.78,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Material(
              color: bg,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onLongPress: onLongPress,
                onTap: onTapRoomInvite,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildBody(context, fg),
                      if (message.reactions.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final entry in _tallyReactions(message.reactions))
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: scheme.surface.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${entry.key} ${entry.value}',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<MapEntry<String, int>> _tallyReactions(List<DmReaction> reactions) {
    final counts = <String, int>{};
    for (final r in reactions) {
      counts[r.emoji] = (counts[r.emoji] ?? 0) + 1;
    }
    return counts.entries.toList();
  }

  Widget _buildBody(BuildContext context, Color fg) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(color: fg);
    if (message.deleted) {
      return Text(
        'Message deleted',
        style: style?.copyWith(fontStyle: FontStyle.italic),
      );
    }
    return switch (message.kind) {
      DmKind.voiceNote => DmVoiceNoteBubble(
          message: message,
          foregroundColor: fg,
        ),
      DmKind.roomInvite when message.invitation != null => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Live room invite',
              style:
                  Theme.of(context).textTheme.labelSmall?.copyWith(color: fg),
            ),
            const SizedBox(height: 4),
            Text(message.invitation!.title, style: style),
          ],
        ),
      DmKind.correction => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.body != null)
              Text(
                message.body!,
                style: style?.copyWith(decoration: TextDecoration.lineThrough),
              ),
            if (message.correctedBody != null)
              Text(message.correctedBody!, style: style),
          ],
        ),
      _ => Text(message.body ?? '', style: style),
    };
  }
}
