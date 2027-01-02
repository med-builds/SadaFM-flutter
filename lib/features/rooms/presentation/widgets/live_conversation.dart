import 'dart:convert';

import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/models/room_text_constraints.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_audience_sheet.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_mention_controller.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_mention_bar.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_comment_input.dart';

import 'package:sadafm_mobile/features/engagements/presentation/widgets/room_poll_panel.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_session_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/models/room_gif.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_comments.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_gif_picker.dart';

class LiveConversation extends StatelessWidget {
  const LiveConversation({
    required this.voice,
    required this.room,
    required this.myId,
    this.nativeLanguage = '',
    this.imageOrigin,
    this.maxVisibleComments,
    this.expandedComments = false,
    this.showPoll = true,
    this.showContext = true,
    this.commentsKey,
    this.commentsFocused = false,
    this.onToggleCommentsFocus,
    this.onReplySelected,
    this.onOpenFullFeed,
    super.key,
  });

  final LiveVoice voice;
  final JoinedRoom room;
  final String myId;
  final String nativeLanguage;
  final Uri? imageOrigin;
  final int? maxVisibleComments;
  final bool expandedComments;
  final bool showPoll;
  final bool showContext;
  final Key? commentsKey;
  final bool commentsFocused;
  final VoidCallback? onToggleCommentsFocus;
  final ValueChanged<RoomMessage>? onReplySelected;
  final VoidCallback? onOpenFullFeed;

  Future<void> _editTopic(BuildContext context, String? current) async {
    final topic = await showRoomSessionSheet<String>(
      context: context,
      voice: voice,
      isScrollControlled: true,
      builder: (_) => _ChatTopicSheet(current: current),
    );
    if (topic == null || !context.mounted) return;
    await voice.perform(
      (id) => topic.isEmpty
          ? voice.api.clearChatTopic(id)
          : voice.api.pinChatTopic(id, topic),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canSendRoomActions = voice.connected && voice.fresh && !voice.busy;
    final isHost = room.role == 'HOST';
    final poll = room.poll;
    final contextControls = [
      if (showPoll && poll != null) RoomPollPanel(voice: voice, room: room),
      if (showContext && room.chatTopic != null) _buildTopic(context),
      if (showContext && isHost && room.mutedCommenters.isNotEmpty)
        _buildMutedCommenters(context, {
          for (final participant in [...room.speakers, ...room.audience])
            participant.id: participant.name,
        }, canSendRoomActions),
    ];
    final comments = RoomComments(
      key: commentsKey ?? ValueKey('room-comments-${room.room.id}'),
      voice: voice,
      room: room,
      myId: myId,
      nativeLanguage: nativeLanguage,
      imageOrigin: imageOrigin,
      maxVisibleComments: maxVisibleComments,
      expanded: expandedComments,
      onReplySelected: onReplySelected,
      onOpenFullFeed: onOpenFullFeed,
    );
    final focusLabel = commentsFocused
        ? context.l.roomBackToConversation
        : context.l.roomViewAllComments;
    final focusIcon = Icon(
      commentsFocused ? Icons.expand_less : Icons.expand_more,
    );
    const focusKey = ValueKey('room-toggle-comments-focus');
    final header = Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              context.l.roomComments,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.titleSmall,
            ),
          ),
        ),
        if (onToggleCommentsFocus != null)
          IconButton(
            key: focusKey,
            tooltip: focusLabel,
            constraints: const BoxConstraints.tightFor(
              width: Space.xxxxl,
              height: Space.xxxxl,
            ),
            onPressed: onToggleCommentsFocus,
            icon: focusIcon,
          ),
        if (showContext && isHost)
          IconButton(
            tooltip: room.chatTopic == null
                ? context.l.setChatTopic
                : context.l.editChatTopic,
            onPressed: canSendRoomActions
                ? () => _editTopic(context, room.chatTopic)
                : null,
            icon: const Icon(Icons.edit_note),
          ),
      ],
    );
    if (expandedComments) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final commentsFloor =
              MediaQuery.textScalerOf(context).scale(16) * 2 + Space.md;
          final showHeader =
              (onToggleCommentsFocus != null || (showContext && isHost)) &&
              constraints.maxHeight >= commentsFloor + Space.xxxxl;
          final contextLimit =
              (constraints.maxHeight -
                      commentsFloor -
                      (showHeader ? Space.xxxxl : 0))
                  .clamp(0.0, constraints.maxHeight)
                  .toDouble();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (contextControls.isNotEmpty && contextLimit > 0)
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: contextLimit),
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.manual,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: contextControls,
                    ),
                  ),
                ),
              if (showHeader) header,
              Expanded(child: comments),
            ],
          );
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...contextControls,
        const SizedBox(height: Space.md),
        header,
        comments,
      ],
    );
  }

  Widget _buildTopic(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.sm),
    child: Row(
      children: [
        Icon(
          Icons.push_pin_outlined,
          size: 18,
          color: context.colors.onSurfaceVariant,
        ),
        const SizedBox(width: Space.sm),
        Expanded(
          child: Text(
            room.chatTopic!,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.text.bodyMedium,
          ),
        ),
      ],
    ),
  );

  Widget _buildMutedCommenters(
    BuildContext context,
    Map<String, String?> names,
    bool canAct,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: Space.sm),
    child: ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(context.l.mutedChatMembers, style: context.text.titleSmall),
      children: [
        for (final id in room.mutedCommenters)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(names[id] ?? context.l.participant),
            trailing: TextButton(
              onPressed: canAct
                  ? () => voice.perform(
                      (roomId) => voice.api.muteCommenter(roomId, id, false),
                    )
                  : null,
              child: Text(context.l.unmuteInRoomChat),
            ),
          ),
      ],
    ),
  );
}

class _ChatTopicSheet extends StatefulWidget {
  const _ChatTopicSheet({required this.current});
  final String? current;

  @override
  State<_ChatTopicSheet> createState() => _ChatTopicSheetState();
}

class _ChatTopicSheetState extends State<_ChatTopicSheet> {
  late final text = TextEditingController(text: widget.current ?? '');

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      Space.lg,
      Space.md,
      Space.lg,
      MediaQuery.viewInsetsOf(context).bottom + Space.md,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.current == null
              ? context.l.setChatTopic
              : context.l.editChatTopic,
          style: context.text.roomSheetTitle,
        ),
        const SizedBox(height: Space.md),
        TextField(
          key: const ValueKey('room-chat-topic'),
          autofocus: true,
          controller: text,
          maxLength: 200,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: context.l.chatTopic),
        ),
        const SizedBox(height: Space.sm),
        FilledButton(
          onPressed: text.text.trim().isEmpty
              ? null
              : () => Navigator.pop(context, text.text.trim()),
          child: Text(context.l.save),
        ),
        if (widget.current != null)
          TextButton(
            onPressed: () => Navigator.pop(context, ''),
            child: Text(context.l.clearChatTopic),
          ),
      ],
    ),
  );
}

class RoomCommentComposer extends StatefulWidget {
  const RoomCommentComposer({
    required this.voice,
    required this.room,
    required this.myId,
    required this.nativeLanguage,
    required this.participants,
    this.imageOrigin,
    required this.gifApiKey,
    this.replyTo,
    this.onClearReply,
    this.focusNode,
    this.keyboardOpen = false,
    super.key,
  });

  final LiveVoice voice;
  final JoinedRoom room;
  final String myId;
  final String nativeLanguage;
  final List<RoomSpeaker> participants;
  final Uri? imageOrigin;
  final String gifApiKey;
  final RoomMessage? replyTo;
  final VoidCallback? onClearReply;
  final FocusNode? focusNode;
  final bool keyboardOpen;

  @override
  State<RoomCommentComposer> createState() => _RoomCommentComposerState();
}

class _RoomCommentComposerState extends State<RoomCommentComposer>
    with RestorationMixin {
  // Draft survives process death via restoration (no storage dependency);
  // it is scoped to one room and cleared once the comment is sent.
  final RestorableString _persistedDraft = RestorableString('');
  final RestorableString _persistedDraftRoomId = RestorableString('');
  final RestorableString _persistedDraftMentions = RestorableString('');

  @override
  String? get restorationId => 'room_comment_composer';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_persistedDraft, 'draft');
    registerForRestoration(_persistedDraftRoomId, 'draft_room_id');
    registerForRestoration(_persistedDraftMentions, 'draft_mentions');
    if (_persistedDraftRoomId.value == widget.room.room.id &&
        _persistedDraft.value.isNotEmpty &&
        widget.voice.draft.isEmpty) {
      widget.voice.draft = _persistedDraft.value;
      try {
        final decoded = jsonDecode(_persistedDraftMentions.value);
        if (decoded is List) {
          widget.voice.draftMentions = decoded
              .whereType<Map<String, dynamic>>()
              .map(RoomCommentMention.fromJson)
              .toList();
        }
      } catch (_) {
        widget.voice.draftMentions = [];
      }
    }
  }

  final _localFocus = FocusNode(debugLabel: 'Room comment');
  FocusNode get _focus => widget.focusNode ?? _localFocus;
  late final _controller = RoomMentionController(
    text: widget.voice.draft,
    mentions: widget.voice.draftMentions,
  )..addListener(_saveDraft);

  // Same payload retried after an ambiguous failure reuses its client id.
  ({String fingerprint, String clientMessageId})? _pendingComment;

  String _clientMessageIdFor(String fingerprint) {
    if (_pendingComment?.fingerprint != fingerprint) {
      _pendingComment = (
        fingerprint: fingerprint,
        clientMessageId: newRoomClientId(),
      );
    }
    return _pendingComment!.clientMessageId;
  }

  void _saveDraft() {
    if (widget.voice.roomId != widget.room.room.id) return;
    widget.voice.draft = _controller.text;
    widget.voice.draftMentions = _controller.mentions;
    _persistedDraft.value = _controller.text;
    _persistedDraftRoomId.value = _controller.text.isEmpty
        ? ''
        : widget.room.room.id;
    _persistedDraftMentions.value = jsonEncode(
      _controller.mentions.map((mention) => mention.toJson()).toList(),
    );
  }

  Future<RoomAudiencePage> _searchParticipants(
    String query,
    String? cursor,
  ) async {
    final response = await widget.voice.api.audience(
      widget.room.room.id,
      cursor: cursor,
      query: query,
    );
    return RoomAudiencePage.fromJson(response.data as Map<String, dynamic>);
  }

  Future<void> _browseListeners() async {
    final query = _controller.activeMention;
    final roomId = widget.room.room.id;
    if (query == null) return;
    final person = await showRoomSessionSheet<RoomSpeaker>(
      context: context,
      voice: widget.voice,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RoomAudienceSheet(
        voice: widget.voice,
        room: widget.voice.joined ?? widget.room,
        currentUserId: widget.myId,
        imageOrigin: widget.imageOrigin,
        pickingMention: true,
        initialQuery: query.query,
      ),
    );
    if (!mounted ||
        person == null ||
        widget.voice.roomId != roomId ||
        _controller.activeMention != query) {
      return;
    }
    if (_controller.selectMention(person)) _focus.requestFocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    _localFocus.dispose();
    _persistedDraft.dispose();
    _persistedDraftRoomId.dispose();
    _persistedDraftMentions.dispose();
    super.dispose();
  }

  Future<void> _sendText() async {
    final draft = _controller.text;
    final value = draft.trim();
    if (!_controller.value.composing.isCollapsed ||
        !validRoomText(value, roomCommentLimit)) {
      return;
    }
    final roomId = widget.room.room.id;
    final voice = widget.voice;
    if (voice.roomId != roomId || voice.joined?.chatMuted != false) return;
    final myId = widget.myId;
    final replyId = widget.replyTo?.id;
    final mentions = _controller.mentionsForTrimmedText;
    final beforeIds =
        voice.joined?.messages.map((message) => message.id).toSet() ??
        const <String>{};
    final sentAt = DateTime.fromMillisecondsSinceEpoch(voice.serverNowMillis);
    bool sameMentions(RoomMessage message) =>
        message.mentions.length == mentions.length &&
        mentions.every(
          (submitted) => message.mentions.any(
            (confirmed) =>
                submitted.userId == confirmed.userId &&
                submitted.offset == confirmed.offset &&
                submitted.length == confirmed.length,
          ),
        );
    final clientMessageId = _clientMessageIdFor(
      'TEXT\u0000$roomId\u0000$value\u0000$replyId\u0000'
      '${mentions.map((m) => '${m.userId}:${m.offset}:${m.length}').join(',')}',
    );
    voice.beginPendingComment(
      PendingRoomComment(
        clientMessageId: clientMessageId,
        roomId: roomId,
        message: RoomMessage(
          id: clientMessageId,
          author: myId,
          content: value,
          type: 'TEXT',
          pinned: false,
          replyTo: replyId,
          mentions: mentions,
        ),
      ),
    );
    final sent = await voice.perform((id) async {
      try {
        await voice.api.comment(
          id,
          type: 'TEXT',
          content: value,
          replyTo: replyId,
          mentions: mentions,
          clientMessageId: clientMessageId,
        );
      } catch (_) {
        voice.settlePendingComment(clientMessageId, sent: false);
        rethrow;
      }
      voice.settlePendingComment(clientMessageId, sent: true);
    });
    if (!sent) voice.settlePendingComment(clientMessageId, sent: false);
    if (sent) _pendingComment = null;
    if (voice.joined?.room.id != roomId ||
        voice.draft != draft ||
        (mounted ? widget.replyTo?.id : voice.draftReplyTo?.id) != replyId) {
      return;
    }
    final reconciled =
        !sent &&
        voice.fresh &&
        (voice.joined?.messages
                .where(
                  (message) =>
                      !beforeIds.contains(message.id) &&
                      message.author == myId &&
                      message.type == 'TEXT' &&
                      message.content == value &&
                      message.replyTo == replyId &&
                      sameMentions(message) &&
                      message.createdAt != null &&
                      !message.createdAt!.isBefore(
                        sentAt.subtract(const Duration(seconds: 3)),
                      ),
                )
                .length ==
            1);
    if (!sent && !reconciled) return;
    voice.draft = '';
    voice.draftMentions = [];
    voice.draftReplyTo = null;
    if (!mounted) return;
    widget.onClearReply?.call();
    setState(_controller.clear);
  }

  Future<void> _openGifPicker() async {
    if (widget.gifApiKey.trim().isEmpty) return;
    final voice = widget.voice;
    final roomId = voice.roomId;
    final replyId = widget.replyTo?.id;
    final gif = await showRoomSessionSheet<RoomGif>(
      context: context,
      voice: voice,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => RoomGifPicker(
        apiKey: widget.gifApiKey,
        customerId: widget.myId,
        language: widget.room.room.language,
      ),
    );
    if (gif == null ||
        !mounted ||
        voice.roomId != roomId ||
        voice.joined?.chatMuted != false) {
      return;
    }
    final clientMessageId = _clientMessageIdFor(
      'GIF\u0000$roomId\u0000${gif.url}\u0000$replyId',
    );
    voice.beginPendingComment(
      PendingRoomComment(
        clientMessageId: clientMessageId,
        roomId: roomId!,
        message: RoomMessage(
          id: clientMessageId,
          author: widget.myId,
          content: gif.url,
          type: 'GIF',
          pinned: false,
          replyTo: replyId,
          width: gif.width,
          height: gif.height,
        ),
      ),
    );
    final sent = await voice.perform((id) async {
      try {
        await voice.api.comment(
          id,
          type: 'GIF',
          content: gif.url,
          replyTo: replyId,
          width: gif.width,
          height: gif.height,
          clientMessageId: clientMessageId,
        );
      } catch (_) {
        voice.settlePendingComment(clientMessageId, sent: false);
        rethrow;
      }
      voice.settlePendingComment(clientMessageId, sent: true);
    });
    if (!sent) voice.settlePendingComment(clientMessageId, sent: false);
    if (sent) _pendingComment = null;
    if (!sent ||
        voice.roomId != roomId ||
        (mounted ? widget.replyTo?.id : voice.draftReplyTo?.id) != replyId ||
        replyId == null) {
      return;
    }
    voice.draftReplyTo = null;
    if (mounted) widget.onClearReply?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.room.chatMuted) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xs),
        child: Semantics(
          liveRegion: true,
          child: Text(context.l.chatPostingMuted),
        ),
      );
    }
    final canSend =
        widget.voice.connected && widget.voice.fresh && !widget.voice.busy;
    final gifEnabled = widget.gifApiKey.trim().isNotEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.replyTo case final reply?)
          Padding(
            padding: const EdgeInsets.only(bottom: Space.xs),
            child: RoomCommentReplyBanner(
              preview: roomCommentPreview(context, reply),
              compact: widget.keyboardOpen,
              onClear: widget.onClearReply,
            ),
          ),
        RoomMentionBar(
          key: ValueKey((widget.room.room.id, widget.myId)),
          controller: _controller,
          focusNode: _focus,
          participants: widget.participants,
          myId: widget.myId,
          replyAuthorId: widget.replyTo?.author,
          recentAuthors: widget.room.messages.reversed.map(
            (message) => message.author,
          ),
          imageOrigin: widget.imageOrigin,
          onSearch: widget.room.hasMoreAudience && canSend
              ? _searchParticipants
              : null,
          onBrowseListeners: widget.room.hasMoreAudience && canSend
              ? _browseListeners
              : null,
        ),
        RoomCommentInput(
          fieldKey: ValueKey('room-comment-composer-${widget.room.room.id}'),
          inDock: true,
          compact: widget.keyboardOpen,
          controller: _controller,
          focusNode: _focus,
          onSend: canSend ? _sendText : null,
          attachmentAction: gifEnabled && canSend
              ? RoomCommentTools(onOpenGif: _openGifPicker)
              : null,
        ),
      ],
    );
  }
}
