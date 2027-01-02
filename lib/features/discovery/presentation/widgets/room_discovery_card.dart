import 'package:sadafm_mobile/design_system/context_menu.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/discovery/models/listed_room.dart';
import 'package:sadafm_mobile/features/rooms/data/room_topic_options.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_session_sheet.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_appearance.dart';

class RoomDiscoveryCard extends StatelessWidget {
  const RoomDiscoveryCard({
    required this.room,
    required this.imageOrigin,
    this.nowMillis = 0,
    this.recommended = false,
    this.followedHost = false,
    required this.currentRoom,
    this.membershipConfirmed = false,
    required this.availabilityUnknown,
    required this.joining,
    this.ended = false,
    this.joinBlocked = false,
    required this.pinned,
    required this.onAction,
    this.onTogglePin,
    this.onHide,
    this.onOpenProfile,
    this.onCancelJoin,
    this.onCreateRoom,
    this.onBrowseRooms,
    super.key,
  });

  static bool useGrid(BuildContext context, double contentWidth) =>
      contentWidth >= SadaBreakpoints.discoveryGrid &&
      !SadaLayout.stacksForLargeText(context, at: 14);

  final ListedRoom room;
  final Uri imageOrigin;
  final int nowMillis;
  final bool recommended;
  final bool followedHost;
  final bool currentRoom;
  final bool membershipConfirmed;
  final bool availabilityUnknown;
  final bool joining;
  final bool ended;
  final bool joinBlocked;
  final bool pinned;
  final VoidCallback onAction;
  final VoidCallback? onTogglePin;
  final VoidCallback? onHide;
  final ValueChanged<String>? onOpenProfile;
  final VoidCallback? onCancelJoin;
  final VoidCallback? onCreateRoom;
  final VoidCallback? onBrowseRooms;

  /// Long-press / menu peek: secondary detail (speakers, topic, activity,
  /// rules) without committing to join. Card tap itself joins directly.
  Future<void> _showPeek(BuildContext context) async {
    final host = room.hostId;
    final preview = host == null
        ? null
        : RoomSpeakerPreview(host, room.host, room.hostAvatarUrl);
    final people = <String, RoomSpeakerPreview>{
      ?host: ?preview,
      for (final speaker in room.speakerProfiles)
        if (speaker.id != host) speaker.id: speaker,
    };
    final topic = room.topic.trim();
    final activity = _activityPresentation(context, room.engagement?.activity);
    // Platform sheet motion: iOS CupertinoSheetRoute (native spring +
    // gesture dismiss), Android modal sheet via SadaMotion.controlSheet
    // (300ms in / 200ms out, drag-handle dismiss retained), wide windows
    // get a dialog. The shared sheet helper takes no animation-style
    // override, so the emphasized curve is applied centrally there /
    // in controlSheet rather than by bypassing the platform sheet here.
    final result = await showRoomContentSheet<String>(
      context: context,
      showDragHandle: true,
      wideDialog: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ListView(
          controller: roomSheetScrollController(sheetContext),
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                Space.md,
                0,
                Space.md,
                Space.xs,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      room.title,
                      style: sheetContext.text.sheetTitle,
                    ),
                  ),
                  const SizedBox(height: Space.xs),
                  Text(
                    [
                      languageLabel(sheetContext, room.language),
                      if (room.host != null)
                        sheetContext.l.roomHostedBy(room.host!),
                      sheetContext.l.roomAttendance(room.count),
                      if (room.seatsOpen case final seats?)
                        sheetContext.l.seatsOpen(seats),
                    ].join(' · '),
                    style: sheetContext.text.bodyMedium?.copyWith(
                      color: sheetContext.colors.onSurfaceVariant,
                    ),
                  ),
                  if (topic.isNotEmpty && topic != room.title.trim()) ...[
                    const SizedBox(height: Space.xs),
                    Text(roomTopicLabel(sheetContext.l, topic)),
                  ],
                  if (activity != null) ...[
                    const SizedBox(height: Space.xs),
                    Text(activity.$1),
                  ],
                  const SizedBox(height: Space.sm),
                  Text(sheetContext.l.roomPeekRules),
                  const SizedBox(height: Space.xs),
                  Text(sheetContext.l.joinMutedListening),
                  const SizedBox(height: Space.md),
                  FilledButton.icon(
                    key: const ValueKey('room-peek-join'),
                    onPressed: ended || joining
                        ? null
                        : () => Navigator.pop(sheetContext, 'join'),
                    icon: const Icon(Icons.headphones, size: 20),
                    label: Text(
                      currentRoom
                          ? sheetContext.l.returnShort
                          : sheetContext.l.joinShort,
                    ),
                  ),
                ],
              ),
            ),
            if (people.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(
                  Space.md,
                  Space.sm,
                  Space.md,
                  Space.xs,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    sheetContext.l.roomKnownPeople,
                    style: sheetContext.text.titleMedium,
                  ),
                ),
              ),
              for (final person in people.values)
                ListTile(
                  leading: PersonAvatar(
                    person.name ??
                        (person.id == host
                            ? sheetContext.l.host
                            : sheetContext.l.participant),
                    radius: 16,
                    imageUrl: person.avatarUrl,
                    imageOrigin: imageOrigin,
                  ),
                  title: Text(
                    person.name ??
                        (person.id == host
                            ? sheetContext.l.host
                            : sheetContext.l.participant),
                  ),
                  subtitle: switch ((
                    person.id == host,
                    person.username?.trim(),
                  )) {
                    (true, final handle?) when handle.isNotEmpty => Text(
                      '${sheetContext.l.host} · @$handle',
                      textDirection: TextDirection.ltr,
                    ),
                    (true, _) => Text(sheetContext.l.host),
                    (false, final handle?) when handle.isNotEmpty => Text(
                      '@$handle',
                      textDirection: TextDirection.ltr,
                    ),
                    _ => null,
                  },
                  onTap: onOpenProfile == null
                      ? null
                      : () => Navigator.pop(sheetContext, person.id),
                ),
            ],
          ],
        ),
      ),
    );
    if (!context.mounted || result == null) return;
    if (result == 'join') {
      onAction();
    } else {
      onOpenProfile?.call(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final foreground = colors.onSurfaceVariant;
    final titleColor = colors.onSurface;
    final canTapCard = !joining && !ended && !joinBlocked;
    final status = ended
        ? context.l.roomEnded
        : currentRoom
        ? context.l.inThisRoom
        : availabilityUnknown
        ? context.l.liveStatusUnknown
        : null;
    final largeText = SadaLayout.stacksForLargeText(context, at: 14);
    final host = room.host ?? context.l.host;
    final actionLabel = currentRoom
        ? context.l.returnShort
        : availabilityUnknown
        ? context.l.tryAgain
        : context.l.joinShort;
    final actionName = currentRoom
        ? context.l.roomReturnNamed(room.title)
        : availabilityUnknown
        ? context.l.tryAgain
        : context.l.roomJoinNamed(room.title);
    final engagement = ended || availabilityUnknown ? null : room.engagement;
    final activity = _activityPresentation(context, engagement?.activity);
    final poll = engagement?.hasOpenPoll(nowMillis) == true
        ? _activityPresentation(context, 'POLL')
        : null;

    final topic = room.topic.trim();
    final showPresetTopic =
        topic.isNotEmpty &&
        topic != room.title.trim() &&
        isPresetRoomTopic(topic);
    final showTopicText =
        topic.isNotEmpty && topic != room.title.trim() && !showPresetTopic;
    final attendance = context.l.roomAttendance(room.count);
    final avatar = PersonAvatar(
      host,
      radius: 18,
      imageUrl: room.hostAvatarUrl,
      imageOrigin: imageOrigin,
    );
    final hostId = room.hostId;
    final hostProfile = onOpenProfile;
    final participants = {
      for (final speaker in room.speakerProfiles)
        if (speaker.id != hostId && speaker.name != room.host)
          speaker.id: speaker,
    }.values.toList();
    final speakerAvatars = participants.take(3).toList();
    final hostLine = room.host == null
        ? availabilityUnknown || ended
              ? const SizedBox.shrink()
              : ExcludeSemantics(
                  child: Text(
                    attendance,
                    style: context.text.bodySmall?.copyWith(color: foreground),
                  ),
                )
        : Row(
            children: [
              if (hostId != null && hostProfile != null)
                IconButton(
                  onPressed: () => hostProfile(hostId),
                  tooltip: context.l.roomHostedBy(host),
                  icon: avatar,
                )
              else ...[
                avatar,
                const SizedBox(width: Space.sm),
              ],
              Expanded(
                // Host/attendance are in the card summary semantics below;
                // the avatar button keeps its own profile action label.
                child: ExcludeSemantics(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        availabilityUnknown
                            ? context.l.roomHostedBy(host)
                            : host,
                        style: context.text.titleSmall?.copyWith(
                          color: titleColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (hostProfile == null &&
                  speakerAvatars.isNotEmpty &&
                  !ended &&
                  !availabilityUnknown) ...[
                const SizedBox(width: Space.sm),
                _SpeakerAvatarStack(
                  speakers: speakerAvatars,
                  imageOrigin: imageOrigin,
                  cutoutColor: currentRoom
                      ? colors.surfaceContainerLowest
                      : ended
                      ? colors.surfaceContainerLow
                      : colors.surfaceContainer,
                ),
              ],
            ],
          );
    final actionText = Semantics(
      liveRegion: joining,
      child: Text(
        joining ? context.l.joining : actionLabel,
        semanticsLabel: joining
            ? context.l.roomJoiningStatus(room.title)
            : actionName,
        textAlign: TextAlign.center,
        softWrap: true,
      ),
    );
    final actionContent = joining
        ? Row(
            key: const ValueKey('room-action-joining'),
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox.square(
                dimension: 18,
                child: SadaLoadingIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: Space.sm),
              Flexible(child: actionText),
              if (onCancelJoin != null)
                TextButton(
                  key: const ValueKey('room-join-cancel'),
                  onPressed: onCancelJoin,
                  child: Text(context.l.cancel),
                ),
            ],
          )
        : currentRoom
        ? FilledButton.tonalIcon(
            key: const ValueKey('room-action-return'),
            style: context.tonalActionStyle,
            onPressed: canTapCard ? onAction : null,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward, size: 20),
            label: actionText,
          )
        : availabilityUnknown
        ? FilledButton.tonalIcon(
            key: const ValueKey('room-action-retry'),
            style: context.tonalActionStyle,
            onPressed: canTapCard ? onAction : null,
            icon: const Icon(Icons.refresh, size: 20),
            label: actionText,
          )
        : FilledButton.icon(
            key: const ValueKey('room-action-join'),
            onPressed: canTapCard ? onAction : null,
            icon: const Icon(Icons.headphones, size: 20),
            label: actionText,
          );
    // Join <-> spinner (and Return/Retry) crossfades in place; the size
    // glide keeps the host line from jumping when the cancel action joins.
    final action = AnimatedSize(
      duration: SadaMotion.duration(context, SadaMotion.standard),
      curve: SadaMotion.emphasizedDecelerate,
      alignment: AlignmentDirectional.centerEnd,
      child: AnimatedSwitcher(
        duration: SadaMotion.duration(context, SadaMotion.standard),
        switchInCurve: SadaMotion.emphasizedDecelerate,
        switchOutCurve: SadaMotion.emphasizedAccelerate,
        layoutBuilder: (current, previous) => Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.96, end: 1).animate(animation),
            child: child,
          ),
        ),
        child: actionContent,
      ),
    );

    final cardColor = currentRoom
        ? colors.surfaceContainerLowest
        : colors.surfaceContainerLow;
    // Inset-grouped card: 20dp concentric radius inside the 16-20dp page
    // margins. Current-room membership also has its text cue below, so
    // the outline is never the only signal.
    const cardRadius = BorderRadius.all(Radius.circular(20));
    final cardShape = currentRoom
        ? RoundedRectangleBorder(
            borderRadius: cardRadius,
            side: BorderSide(color: colors.primary, width: 1.5),
          )
        : const RoundedRectangleBorder(borderRadius: cardRadius);

    // VoiceOver/TalkBack: the descriptive card content is one element
    // (title/host/language as label, live state/attendance/activity as
    // value). Join, menu and profile buttons remain separate actions;
    // avatars are decorative here and already excluded by PersonAvatar.
    final summaryLabel = [
      room.title,
      if (room.host != null) context.l.roomHostedBy(host),
      languageLabel(context, room.language),
      if (showTopicText || showPresetTopic) roomTopicLabel(context.l, topic),
    ].join(', ');
    final summaryValue = [
      status ?? context.l.live,
      if (!ended && !availabilityUnknown) attendance,
      if (activity != null) activity.$1,
      if (poll != null) poll.$1,
      if (pinned) context.l.pinRoom,
    ].join(', ');

    final card = currentRoom ? Card.outlined : Card.filled;
    return _PressScale(
      builder: (context, onHighlightChanged) => card(
        margin: EdgeInsets.zero,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        color: cardColor,
        shape: cardShape,
        child: InkWell(
          // Whole card joins with a visible press/focus state; inner
          // buttons (host, menu, participants, the explicit Join button)
          // keep winning their own gestures.
          customBorder: cardShape,
          splashColor: colors.primary.withValues(alpha: 0.08),
          highlightColor: colors.primary.withValues(alpha: 0.04),
          focusColor: colors.primary.withValues(alpha: 0.08),
          hoverColor: colors.primary.withValues(alpha: 0.04),
          onTap: canTapCard ? onAction : null,
          onHighlightChanged: onHighlightChanged,
          onLongPress: () => _showPeek(context),
          child: Padding(
            padding: const EdgeInsets.all(Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Semantics(
                        container: true,
                        header: true,
                        label: summaryLabel,
                        value: summaryValue,
                        excludeSemantics: true,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              room.title,
                              style: context.text.titleMedium?.copyWith(
                                color: titleColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: Space.xs),
                            // One decision line: language · host · seats/people.
                            // Topic/activity/reason live in the peek sheet.
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    [
                                      languageLabel(context, room.language),
                                      if (room.host != null)
                                        context.l.roomHostedBy(host),
                                      if (!ended && !availabilityUnknown)
                                        room.seatsOpen == null
                                            ? attendance
                                            : context.l.seatsOpen(
                                                room.seatsOpen!,
                                              ),
                                    ].join(' · '),
                                    style: context.text.bodyMedium?.copyWith(
                                      color: foreground,
                                    ),
                                  ),
                                ),
                                if (pinned)
                                  Icon(
                                    Icons.push_pin_outlined,
                                    color: colors.primary,
                                    size: 24,
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (true)
                      SadaContextMenu(
                        tooltip: context.l.roomOptions,
                        items: [
                          SadaMenuAction(
                            icon: Icons.info_outline,
                            label: context.l.roomDetails,
                            onPressed: () => _showPeek(context),
                          ),
                          if (onTogglePin != null)
                            SadaMenuAction(
                              icon: Icons.push_pin_outlined,
                              label: pinned
                                  ? context.l.unpinRoom
                                  : context.l.pinRoom,
                              onPressed: onTogglePin,
                            ),
                          if (onHide != null)
                            SadaMenuAction(
                              icon: Icons.visibility_off_outlined,
                              label: context.l.notInterested,
                              onPressed: onHide,
                            ),
                        ],
                      ),
                  ],
                ),
                if (status != null) const SizedBox(height: Space.xs),
                Align(
                  key: const ValueKey('room-availability-cue'),
                  alignment: AlignmentDirectional.centerStart,
                  child: SadaStateArrival(
                    identity: room.id,
                    ready:
                        currentRoom &&
                        membershipConfirmed &&
                        !joining &&
                        !ended,
                    accent: SadaEnergy.electricAqua,
                    child: status == null
                        ? const SizedBox.shrink()
                        : SadaStatusCue(
                            icon: ended
                                ? Icons.event_busy_outlined
                                : currentRoom
                                ? Icons.headphones_outlined
                                : Icons.info_outline,
                            label: status,
                            color: currentRoom ? colors.primary : foreground,
                          ),
                  ),
                ),
                const SizedBox(height: Space.sm),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (ended) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          hostLine,
                          if (onBrowseRooms != null ||
                              onCreateRoom != null) ...[
                            const SizedBox(height: Space.sm),
                            Wrap(
                              spacing: Space.sm,
                              runSpacing: Space.xs,
                              children: [
                                if (onBrowseRooms != null)
                                  FilledButton.tonal(
                                    style: context.tonalActionStyle,
                                    onPressed: onBrowseRooms,
                                    child: Text(context.l.discoveryAllRooms),
                                  ),
                                if (onCreateRoom != null)
                                  FilledButton(
                                    onPressed: onCreateRoom,
                                    child: Text(context.l.createRoom),
                                  ),
                              ],
                            ),
                          ],
                        ],
                      );
                    }
                    if (joining) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          hostLine,
                          const SizedBox(height: Space.xs),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: action,
                          ),
                        ],
                      );
                    }
                    if (largeText || constraints.maxWidth < 272) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          hostLine,
                          const SizedBox(height: Space.xs),
                          Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: action,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: hostLine),
                        const SizedBox(width: Space.sm),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: constraints.maxWidth * 0.45,
                          ),
                          child: action,
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Card press feedback: a slight scale down while the card's own InkWell
/// is highlighted (inner buttons keep their own gestures and do not scale
/// the card), springing back on release. Interruptible implicit motion;
/// Reduce Motion keeps the resting geometry and the ink state alone.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.builder});

  final Widget Function(
    BuildContext context,
    ValueChanged<bool> onHighlightChanged,
  )
  builder;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  var _pressed = false;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    return AnimatedScale(
      scale: _pressed && !reduceMotion ? 0.98 : 1,
      duration: SadaMotion.duration(context, SadaMotion.standard),
      curve: _pressed ? SadaMotion.emphasizedDecelerate : SadaMotion.spring,
      child: widget.builder(context, (highlighted) {
        if (mounted && _pressed != highlighted) {
          setState(() => _pressed = highlighted);
        }
      }),
    );
  }
}

typedef _ActivityPresentation = (String, IconData, Color, Color);

_ActivityPresentation? _activityPresentation(
  BuildContext context,
  String? code,
) {
  final content = switch (code) {
    'HOT_SEAT' => (context.l.hotSeat, Icons.local_fire_department_outlined),
    'QUIZ_ROUND' => (context.l.quiz, Icons.bolt),
    'WORD_CHALLENGE' => (context.l.wordClue, Icons.translate),
    'TWO_TRUTHS' => (context.l.twoTruths, Icons.theater_comedy_outlined),
    'FINISH_SENTENCE' => (context.l.storyChain, Icons.auto_stories_outlined),
    'POLL' => (context.l.poll, Icons.poll_outlined),
    _ => null,
  };
  if (content == null) return null;
  final tone = activityAccent(code).colors(context.colors);
  return (content.$1, content.$2, tone.container, tone.onContainer);
}

class _SpeakerAvatarStack extends StatelessWidget {
  const _SpeakerAvatarStack({
    required this.speakers,
    required this.imageOrigin,
    required this.cutoutColor,
  });

  final List<RoomSpeakerPreview> speakers;
  final Uri imageOrigin;
  final Color cutoutColor;

  @override
  Widget build(BuildContext context) {
    const speakerRadius = 13.0;
    const speakerDiameter = speakerRadius * 2;
    const step = 18.0;
    final totalWidth = speakerDiameter + step * (speakers.length - 1);

    return SizedBox(
      width: totalWidth,
      height: speakerDiameter,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (var i = speakers.length - 1; i >= 0; i--)
            PositionedDirectional(
              start: i * step,
              top: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: cutoutColor, width: 2),
                ),
                child: PersonAvatar(
                  speakers[i].name ?? context.l.participant,
                  radius: speakerRadius - 2,
                  imageUrl: speakers[i].avatarUrl,
                  imageOrigin: imageOrigin,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
