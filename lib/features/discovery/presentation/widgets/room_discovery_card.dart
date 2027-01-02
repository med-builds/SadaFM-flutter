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

  Future<void> _showPeople(BuildContext context) async {
    final host = room.hostId;
    final preview = host == null
        ? null
        : RoomSpeakerPreview(host, room.host, room.hostAvatarUrl);
    final people = <String, RoomSpeakerPreview>{
      ?host: ?preview,
      for (final speaker in room.speakerProfiles)
        if (speaker.id != host) speaker.id: speaker,
    };
    final selected = await showRoomContentSheet<String>(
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
              child: Semantics(
                header: true,
                child: Text(
                  sheetContext.l.roomKnownPeople,
                  style: sheetContext.text.sheetTitle,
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
                onTap: () => Navigator.pop(sheetContext, person.id),
              ),
          ],
        ),
      ),
    );
    if (context.mounted && selected != null) onOpenProfile?.call(selected);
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
    final canShowPeople =
        !availabilityUnknown &&
        !ended &&
        onOpenProfile != null &&
        (room.hostId != null || room.speakerProfiles.isNotEmpty);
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
    final moreCount =
        room.count - speakerAvatars.length - (hostId == null ? 0 : 1);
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
                      if (!availabilityUnknown && !ended)
                        Text(
                          room.count == 1
                              ? context.l.host
                              : '${context.l.host} · $attendance',
                          style: context.text.bodySmall?.copyWith(
                            color: foreground,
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
    final action = joining
        ? Row(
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
            style: context.tonalActionStyle,
            onPressed: canTapCard ? onAction : null,
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_forward, size: 20),
            label: actionText,
          )
        : availabilityUnknown
        ? FilledButton.tonalIcon(
            style: context.tonalActionStyle,
            onPressed: canTapCard ? onAction : null,
            icon: const Icon(Icons.refresh, size: 20),
            label: actionText,
          )
        : FilledButton.icon(
            onPressed: canTapCard ? onAction : null,
            icon: const Icon(Icons.headphones, size: 20),
            label: actionText,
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

    // Language and attendance describe the room; they aren't filter buttons.
    final languageMetadata = Text(
      languageLabel(context, room.language),
      style: context.text.labelLarge?.copyWith(color: foreground),
    );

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
    return card(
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
                          Wrap(
                            spacing: Space.xs,
                            runSpacing: Space.xs,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              languageMetadata,
                              if (showPresetTopic) _TopicMetadata(topic: topic),
                              if (!ended && !availabilityUnknown)
                                _ParticipantCountMetadata(
                                  count: room.count,
                                  semanticsLabel: attendance,
                                ),
                              if (!ended &&
                                  !availabilityUnknown &&
                                  room.handRaiseCount > 0)
                                Semantics(
                                  label: context.l.roomHandRaiseCount(
                                    room.handRaiseCount,
                                  ),
                                  excludeSemantics: true,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: Space.xs,
                                    children: [
                                      Icon(
                                        Icons.back_hand_outlined,
                                        size: 14,
                                        color: foreground,
                                      ),
                                      Text(
                                        '${room.handRaiseCount}',
                                        style: context.text.labelMedium
                                            ?.copyWith(color: foreground),
                                      ),
                                    ],
                                  ),
                                ),
                              if (!availabilityUnknown &&
                                  !ended &&
                                  !currentRoom &&
                                  (followedHost || recommended))
                                _ReasonPill(
                                  label: followedHost
                                      ? context.l.roomRecommendationFollowedHost
                                      : context
                                            .l
                                            .roomRecommendationLearningLanguage,
                                  followedHost: followedHost,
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
                  if (onTogglePin != null || onHide != null || canShowPeople)
                    SadaContextMenu(
                      tooltip: context.l.roomOptions,
                      items: [
                        if (canShowPeople)
                          SadaMenuAction(
                            icon: Icons.people_outline,
                            label: context.l.roomKnownPeople,
                            onPressed: () => _showPeople(context),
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
                      currentRoom && membershipConfirmed && !joining && !ended,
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
              if (activity != null || poll != null) ...[
                const SizedBox(height: Space.xs),
                Wrap(
                  spacing: Space.xs,
                  runSpacing: Space.xs,
                  children: [
                    if (activity != null)
                      _ActivityBadge(presentation: activity),
                    if (poll != null) _ActivityBadge(presentation: poll),
                  ],
                ),
              ],
              if (showTopicText) ...[
                const SizedBox(height: Space.xs),
                ExcludeSemantics(
                  child: Text(
                    topic,
                    style: context.text.bodyMedium?.copyWith(color: foreground),
                  ),
                ),
              ],
              const SizedBox(height: Space.sm),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (ended) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        hostLine,
                        if (onBrowseRooms != null || onCreateRoom != null) ...[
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
              if (hostProfile != null && participants.isNotEmpty && !ended) ...[
                const SizedBox(height: Space.xs),
                Wrap(
                  spacing: Space.xxs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final speaker in speakerAvatars)
                      IconButton(
                        tooltip: speaker.name ?? context.l.participant,
                        onPressed: () => hostProfile(speaker.id),
                        icon: PersonAvatar(
                          speaker.name ?? context.l.participant,
                          radius: 16,
                          imageUrl: speaker.avatarUrl,
                          imageOrigin: imageOrigin,
                        ),
                      ),
                    if (moreCount > 0)
                      ExcludeSemantics(
                        child: Container(
                          constraints: const BoxConstraints(
                            minWidth: 32,
                            minHeight: 32,
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: Space.xs,
                          ),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '+$moreCount',
                            style: context.text.labelMedium?.copyWith(
                              color: foreground,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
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

class _ParticipantCountMetadata extends StatelessWidget {
  const _ParticipantCountMetadata({
    required this.count,
    required this.semanticsLabel,
  });
  final int count;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.xs,
        children: [
          Icon(Icons.people_outline, size: 14, color: colors.onSurfaceVariant),
          Text(
            '$count',
            style: context.text.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopicMetadata extends StatelessWidget {
  const _TopicMetadata({required this.topic});
  final String topic;

  @override
  Widget build(BuildContext context) {
    final (icon, accent) = roomTopicStyle(topic);
    final tone = accent.colors(context.colors);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: Space.xs,
      children: [
        ExcludeSemantics(child: Icon(icon, size: 14, color: tone.ink)),
        Flexible(
          child: Text(
            roomTopicLabel(context.l, topic),
            style: context.text.labelMedium?.copyWith(
              color: context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActivityBadge extends StatelessWidget {
  const _ActivityBadge({required this.presentation});
  final _ActivityPresentation presentation;

  @override
  Widget build(BuildContext context) {
    final (label, icon, background, foreground) = presentation;
    // Informational only: a labeled pill, not a chip-shaped button.
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.sm,
          vertical: Space.xxs,
        ),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Space.xs,
          children: [
            Icon(icon, color: foreground, size: 16),
            Flexible(
              child: Text(
                label,
                style: context.text.labelMedium?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Web room-reason pill: spoken container, social container for followed host.
class _ReasonPill extends StatelessWidget {
  const _ReasonPill({required this.label, required this.followedHost});
  final String label;
  final bool followedHost;
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.sm,
        vertical: Space.xxs,
      ),
      decoration: BoxDecoration(
        color: followedHost
            ? colors.secondaryContainer
            : colors.primaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: context.text.labelMedium?.copyWith(
          color: followedHost
              ? colors.onSecondaryContainer
              : colors.onPrimaryContainer,
        ),
      ),
    );
  }
}
