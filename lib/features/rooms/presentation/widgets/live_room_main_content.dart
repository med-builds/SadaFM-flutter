import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_attention.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/live_activity_panel.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_appearance.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_answer_option.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_editor.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/room_poll_panel.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/models/room_standings.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/live_conversation.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_adaptive_layout.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/stage_people.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/stage_layout.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/stage_speakers.dart';

enum LiveRoomFocus { conversation, activity, comments }

class LiveRoomMainContent extends StatefulWidget {
  const LiveRoomMainContent({
    required this.voice,
    required this.room,
    required this.currentUserId,
    required this.nativeLanguage,
    required this.imageOrigin,
    required this.focus,
    required this.onFocusChanged,
    required this.onReplySelected,
    required this.keyboardOpen,
    required this.splitLayout,
    this.onComposeActivity,
    this.composingActivity = false,
    this.interactionInProgress = false,
    this.onCloseActivityComposer,
    this.initialPoll,
    super.key,
  });

  final LiveVoice voice;
  final JoinedRoom room;
  final String currentUserId;
  final String nativeLanguage;
  final Uri imageOrigin;
  final LiveRoomFocus focus;
  final ValueChanged<LiveRoomFocus> onFocusChanged;
  final ValueChanged<RoomMessage> onReplySelected;
  final bool keyboardOpen;
  final bool splitLayout;
  final VoidCallback? onComposeActivity;
  final bool composingActivity, interactionInProgress;
  final bool? initialPoll;
  final VoidCallback? onCloseActivityComposer;

  @override
  State<LiveRoomMainContent> createState() => _LiveRoomMainContentState();
}

class _LiveRoomMainContentState extends State<LiveRoomMainContent> {
  bool? _compactConversationStage;
  bool _preferPoll = false;
  late bool? _requestedPoll = widget.initialPoll;
  bool _explicitActivity = false;
  (Object?, Object?)? _activityPair;
  (ActivityAttention, ActivityAttention) _observedAttention = (
    ActivityAttention.idle,
    ActivityAttention.idle,
  );
  final _stageKey = GlobalKey();
  final _activityKey = GlobalKey();
  final _conversationKey = GlobalKey();
  final _commentsKey = GlobalKey();

  @override
  void didUpdateWidget(covariant LiveRoomMainContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialPoll != oldWidget.initialPoll) {
      _requestedPoll = widget.initialPoll;
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final room = widget.room;
      final focus = widget.focus;
      final activityFocus = focus == LiveRoomFocus.activity;
      final commentsFocus = focus == LiveRoomFocus.comments;
      final wide = widget.splitLayout;
      final hasGame = room.activity != null;
      final hasPoll = room.poll != null;
      final hasActivity = hasGame || hasPoll;
      final gameAttention = liveGameAttention(
        room,
        widget.currentUserId,
        serverNowMillis: widget.voice.serverNowMillis,
      );
      final pollAttention = livePollAttention(
        room,
        serverNowMillis: widget.voice.serverNowMillis,
      );
      final actionsReady =
          widget.voice.connected && widget.voice.fresh && !widget.voice.busy;
      final pair = (room.activity?['id'], room.poll?['id']);
      if (_activityPair != pair) {
        final previous = _activityPair;
        _activityPair = pair;
        // A new identity starts with no observed action, even if its
        // priority happens to equal the preceding activity's priority.
        _observedAttention = (
          previous?.$1 == pair.$1
              ? _observedAttention.$1
              : ActivityAttention.idle,
          previous?.$2 == pair.$2
              ? _observedAttention.$2
              : ActivityAttention.idle,
        );
        final keepsSelection =
            previous != null &&
            (_preferPoll
                ? previous.$2 != null && previous.$2 == pair.$2
                : previous.$1 != null && previous.$1 == pair.$1);
        if (!keepsSelection) {
          _explicitActivity = false;
          _preferPoll =
              hasPoll &&
              (!hasGame || pollAttention.index > gameAttention.index);
        }
      }
      // A native action can choose the exact poll or game once, even if
      // both are open. Do not override later explicit browsing or drafts.
      if (_requestedPoll case final requested?) {
        _requestedPoll = null;
        if (hasActivity && activityFocus && !widget.composingActivity) {
          _preferPoll = hasPoll && (requested || !hasGame);
          _explicitActivity = true;
        }
      }
      // A contextual text editor always belongs to the game, never the poll.
      if (widget.composingActivity && hasGame) _preferPoll = false;
      if (activityFocus && hasActivity) _explicitActivity = true;
      final browsing =
          !_explicitActivity &&
          actionsReady &&
          focus == LiveRoomFocus.conversation &&
          !widget.keyboardOpen &&
          !widget.composingActivity &&
          !widget.interactionInProgress;
      if (browsing) {
        if (hasGame &&
            hasPoll &&
            shouldPromoteActivity(
              current: _preferPoll ? pollAttention : gameAttention,
              alternate: _preferPoll ? gameAttention : pollAttention,
              previousAlternate: _preferPoll
                  ? _observedAttention.$1
                  : _observedAttention.$2,
            )) {
          _preferPoll = !_preferPoll;
        }
        // Do not consume a new action while the participant is typing,
        // viewing a menu or waiting for a fresh connection.
        _observedAttention = (gameAttention, pollAttention);
      }
      final showingPoll = hasPoll && (_preferPoll || !hasGame);
      final paneWidth = wide
          ? (bounds.maxWidth - roomPaneGap) / 2
          : bounds.maxWidth;
      final poll = room.poll;
      final options = [
        if (poll?['optionA'] is String) poll!['optionA'] as String,
        if (poll?['optionB'] is String) poll!['optionB'] as String,
      ];
      final inlinePoll =
          showingPoll &&
          !activityFocus &&
          ((poll?['status'] == 'OPEN' && poll?['anonymous'] != false) ||
              (poll?['status'] == 'CLOSED' &&
                  poll?['resultsHidden'] != true)) &&
          InlineRoomChoices.fits(context, paneWidth, options);
      final game = room.activity;
      final rawGameOptions = game?['options'] ?? game?['statements'];
      final gameOptions =
          rawGameOptions is List && rawGameOptions.every((v) => v is String)
          ? rawGameOptions.cast<String>()
          : <String>[];
      final inlineGame =
          !showingPoll &&
          !activityFocus &&
          canChooseActivityAnswer(
            room,
            widget.currentUserId,
            serverNowMillis: widget.voice.serverNowMillis,
          ) &&
          game?['flagAssetId'] == null &&
          InlineRoomChoices.fits(context, paneWidth, gameOptions);
      final inlineWord =
          !showingPoll &&
          !activityFocus &&
          game?['type'] == 'WORD_CHALLENGE' &&
          !widget.composingActivity;
      final turn =
          room.activityTurnUserId == widget.currentUserId &&
          room.role != 'LISTENER';
      final inlineQuick =
          !showingPoll &&
          !activityFocus &&
          !widget.composingActivity &&
          ((game?['type'] == 'HOT_SEAT' && (room.canManage || turn)) ||
              (game?['type'] == 'FINISH_SENTENCE' &&
                  game?['status'] != 'COMPLETED' &&
                  game?['storyLineSubmitted'] == true &&
                  (room.canManage || turn)) ||
              (game?['type'] == 'TWO_TRUTHS' &&
                  game?['oddIndex'] == null &&
                  (room.canManage ||
                      game?['authorId'] == widget.currentUserId)));
      final explanation = game?['type'] == 'TWO_TRUTHS'
          ? (game?['oddExplanation'])
          : (game?['explanation']);
      final inlineResult =
          !showingPoll &&
          !activityFocus &&
          (game?['answerIndex'] is int || game?['oddIndex'] is int) &&
          explanation is String &&
          explanation.trim().isNotEmpty;
      final canSwitchActivity = hasGame && hasPoll;
      final fit = fitRoomStage(
        paneWidth: paneWidth,
        paneHeight: bounds.maxHeight,
        speakers: room.speakers.length,
        textSize: MediaQuery.textScalerOf(context).scale(16),
        largeText: SadaLayout.stacksForLargeText(context),
        keyboardOpen: widget.keyboardOpen,
        split: wide,
        hasActivityPeek:
            hasActivity && !activityFocus && (!commentsFocus || wide),
        gameMode: hasActivity && !commentsFocus,
        activityAccessoryRow: roomActivityActionsWrap(
          width: paneWidth - 2 * Space.sm,
          largeText: SadaLayout.stacksForLargeText(context),
          timer: showingPoll
              ? (poll?['status'] == 'OPEN' && poll?['endsAt'] is int)
              : (game?['endsAt'] is int || game?['quizReviewEndsAt'] is int),
          standings:
              !showingPoll &&
              room.standings
                  .forMode(RoomStandingMode.forActivity(game?['type']))
                  .isNotEmpty,
          alternate: canSwitchActivity,
          primary:
              !showingPoll &&
              widget.onComposeActivity != null &&
              !widget.composingActivity &&
              actionsReady,
          labeledAlternate: paneWidth >= 480,
        ),
        inlineActivityHeight: inlinePoll
            ? InlineRoomChoices.reservedHeight
            : inlineGame
            ? InlineRoomChoices.heightFor(gameOptions) + (inlineQuick ? 56 : 0)
            : inlineWord
            ? 150
            : inlineQuick || inlineResult
            ? 80
            : 0,
      );
      final gameStage = hasActivity && !commentsFocus && fit.grid;
      final canShowGrid =
          fit.grid &&
          !commentsFocus &&
          (!activityFocus ||
              wide ||
              bounds.maxHeight >=
                  stageGridBudget(
                        paneWidth,
                        room.speakers.length,
                        MediaQuery.textScalerOf(context).scale(16),
                        SadaLayout.stacksForLargeText(context),
                      ) +
                      330);
      final compactStage = !canShowGrid || (_compactConversationStage ?? false);
      final showPresence = fit.summary;
      final showStageTools = compactStage ? fit.summaryWithAudience : fit.grid;

      void showSpeakers() => showRoomStageRoster(
        context: context,
        voice: widget.voice,
        room: room,
        currentUserId: widget.currentUserId,
        imageOrigin: widget.imageOrigin,
      );

      final openActivity = activityFocus
          ? null
          : () {
              _explicitActivity = true;
              widget.onFocusChanged(LiveRoomFocus.activity);
            };
      final switchLabel = showingPoll
          ? RoomActivity.values
                    .where((v) => v.code == room.activity?['type'])
                    .firstOrNull
                    ?.label(context) ??
                context.l.roomActivity
          : context.l.poll;
      final alternateAttention = showingPoll ? gameAttention : pollAttention;
      final currentAttention = showingPoll ? pollAttention : gameAttention;
      final alternateCode = showingPoll
          ? (room.activity?['type'] as String?)
          : 'POLL';
      Widget switchActivity() => RoomActivitySwitch(
        key: const ValueKey('room-switch-activity'),
        label: switchLabel,
        code: alternateCode,
        actionHint: actionsReady
            ? (showingPoll &&
                      canSubmitTruthsStatements(room, widget.currentUserId)
                  ? context.l.activityTruthsAdd
                  : activityAttentionHint(
                      context,
                      alternateAttention,
                      alternateCode,
                    ))
            : null,
        prominent:
            actionsReady &&
            (currentAttention == ActivityAttention.idle ||
                alternateAttention == ActivityAttention.personalTurn) &&
            alternateAttention.index > currentAttention.index,
        showLabel: paneWidth >= 480,
        onPressed: () {
          if (activityFocus) FocusManager.instance.primaryFocus?.unfocus();
          if (!showingPoll && widget.composingActivity) {
            widget.onCloseActivityComposer?.call();
          }
          setState(() {
            _explicitActivity = true;
            _preferPoll = !showingPoll;
          });
        },
      );
      final activity = showingPoll
          ? RoomPollPanel(
              voice: widget.voice,
              room: room,
              onOpenFocus: openActivity,
              inlineVote: fit.activityInline,
              alternate: canSwitchActivity && !activityFocus
                  ? switchActivity()
                  : null,
            )
          : LiveActivityPanel(
              widget.voice,
              room,
              widget.currentUserId,
              key: _activityKey,
              onOpenFocus: openActivity,
              onComposeActivity: widget.onComposeActivity,
              composingActivity: widget.composingActivity,
              inlineAnswer: fit.activityInline && inlineGame,
              inlineWord: fit.activityInline && inlineWord,
              inlineQuick: fit.activityInline && inlineQuick,
              inlineResult: fit.activityInline && inlineResult,
              alternate: canSwitchActivity && !activityFocus
                  ? switchActivity()
                  : null,
            );
      Widget activityPreview() => activity;
      final stage = Column(
        key: const ValueKey('room-fixed-stage'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showPresence)
            StageSpeakers(
              key: _stageKey,
              voice: widget.voice,
              room: room,
              currentUserId: widget.currentUserId,
              imageOrigin: widget.imageOrigin,
              compact: compactStage,
              summaryOnly: compactStage,
              gameMode: gameStage,
              onShowAll:
                  gameStage ||
                      !compactStage ||
                      !showStageTools ||
                      widget.keyboardOpen
                  ? showSpeakers
                  : null,
            ),
          if (showStageTools && !gameStage)
            Row(
              children: [
                Expanded(
                  child: StagePeople(
                    voice: widget.voice,
                    room: room,
                    currentUserId: widget.currentUserId,
                    imageOrigin: widget.imageOrigin,
                  ),
                ),
                if (!widget.keyboardOpen)
                  IconButton(
                    key: ValueKey(
                      compactStage
                          ? 'room-show-full-stage'
                          : 'room-show-compact-stage',
                    ),
                    tooltip: compactStage
                        ? context.l.roomShowFullStage
                        : context.l.roomCompactStage,
                    constraints: const BoxConstraints.tightFor(
                      width: Space.xxxxl,
                      height: Space.xxxxl,
                    ),
                    onPressed: () {
                      if (compactStage && !fit.grid) {
                        showSpeakers();
                      } else {
                        if (focus != LiveRoomFocus.conversation) {
                          widget.onFocusChanged(LiveRoomFocus.conversation);
                        }
                        setState(
                          () => _compactConversationStage = !compactStage,
                        );
                      }
                    },
                    icon: Icon(
                      compactStage ? Icons.unfold_more : Icons.unfold_less,
                    ),
                  ),
              ],
            ),
        ],
      );
      final fullComments = wide || !activityFocus;
      final conversation = LiveConversation(
        key: _conversationKey,
        commentsKey: _commentsKey,
        voice: widget.voice,
        room: room,
        myId: widget.currentUserId,
        imageOrigin: widget.imageOrigin,
        maxVisibleComments: fullComments ? null : 1,
        expandedComments: fullComments,
        showPoll: false,
        showContext: !widget.keyboardOpen && !activityFocus,
        commentsFocused: focus == LiveRoomFocus.comments,
        onToggleCommentsFocus: widget.keyboardOpen
            ? null
            : () => widget.onFocusChanged(
                focus == LiveRoomFocus.comments
                    ? LiveRoomFocus.conversation
                    : LiveRoomFocus.comments,
              ),
        nativeLanguage: widget.nativeLanguage,
        onReplySelected: room.chatMuted ? null : widget.onReplySelected,
        onOpenFullFeed: () => widget.onFocusChanged(LiveRoomFocus.conversation),
      );

      Widget activityHeader() => Row(
        children: [
          Expanded(
            child: TextButton.icon(
              key: const ValueKey('room-return-to-conversation'),
              onPressed: () =>
                  widget.onFocusChanged(LiveRoomFocus.conversation),
              style: TextButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
              ),
              icon: const Icon(Icons.close_fullscreen),
              label: Text(context.l.roomFocusConversation),
            ),
          ),
          if (canSwitchActivity) switchActivity(),
        ],
      );

      Widget activityPane({bool fitContent = false}) => LayoutBuilder(
        builder: (context, pane) {
          // A short IME/landscape window must still be scrollable, even if
          // there is not enough height for the fixed header.
          if (pane.maxHeight < 96) {
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [activityHeader(), activity],
              ),
            );
          }
          return Column(
            mainAxisSize: fitContent ? MainAxisSize.min : MainAxisSize.max,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              activityHeader(),
              Flexible(
                fit: fitContent ? FlexFit.loose : FlexFit.tight,
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.manual,
                  child: activity,
                ),
              ),
            ],
          );
        },
      );
      if (wide) {
        return RoomAdaptiveLayout(
          key: ValueKey(
            commentsFocus
                ? 'live-room-expanded-comments'
                : 'live-room-expanded-content',
          ),
          split: true,
          stage: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (activityFocus) ...[
                if (showPresence)
                  Flexible(child: SingleChildScrollView(child: stage)),
                Expanded(flex: 2, child: activityPane()),
              ] else
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        stage,
                        if (fit.activityPeek) activityPreview(),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          conversation: conversation,
        );
      }
      if (activityFocus) {
        return Column(
          key: const ValueKey('live-room-activity-focus'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stage,
            Expanded(
              child: LayoutBuilder(
                builder: (context, area) {
                  final previewHeight = roomActivityCommentsReserve(
                    area.maxHeight,
                    MediaQuery.textScalerOf(context).scale(14),
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: area.maxHeight - previewHeight,
                        ),
                        child: activityPane(fitContent: true),
                      ),
                      if (previewHeight > 0)
                        Expanded(
                          child: SingleChildScrollView(
                            keyboardDismissBehavior:
                                ScrollViewKeyboardDismissBehavior.manual,
                            child: conversation,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        );
      }
      return RoomAdaptiveLayout(
        key: ValueKey(
          commentsFocus
              ? 'live-room-comments-focus'
              : 'live-room-stacked-content',
        ),
        split: false,
        stage: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            stage,
            if (showPresence)
              Divider(
                height: 1,
                thickness: 1,
                color: context.colors.outlineVariant,
              ),
            if (fit.activityPeek) activityPreview(),
          ],
        ),
        conversation: conversation,
      );
    },
  );
}
