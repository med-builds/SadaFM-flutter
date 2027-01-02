import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';
import 'package:sadafm_mobile/features/rooms/models/room_text_constraints.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/app/local_store.dart';
import 'package:sadafm_mobile/design_system/language_picker.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/discovery/models/daily_conversation_prompt.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/data/room_topic_options.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/conversation_starter_suggestion.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/leave_live_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/language_exchange_choices.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

// Backend CommunicationConstants: MIN_STAGE_SEATS=2, MAX_STAGE_SEATS=12,
// DEFAULT_STAGE_SEATS=8 (host included).
const _minStageSeats = 2;
const _maxStageSeatsLimit = 12;
const _defaultStageSeats = 8;
const _draftKey = 'create-room-draft-v1';

Future<String?> showCreateRoomSheet(
  BuildContext context, {
  String? initialTitle,
  String? initialLanguage,
  String? initialNativeLanguage,
  String? initialTopic,
  int? initialMaxStageSeats,
  bool allowRoomSwitch = false,
}) {
  final size = MediaQuery.sizeOf(context);
  final fullScreen =
      size.height < 560 || SadaLayout.stacksForLargeText(context, at: 20);
  return showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: !fullScreen,
    sheetAnimationStyle: SadaMotion.controlSheet(context),
    backgroundColor: context.colors.surface,
    shape: fullScreen ? const RoundedRectangleBorder() : SadaShapes.sheet,
    constraints: BoxConstraints(
      maxWidth: SadaBreakpoints.modalMaxWidth,
      maxHeight: size.height * (fullScreen ? 1 : .92),
    ),
    builder: (_) => CreateRoomSheet(
      initialTitle: initialTitle,
      initialLanguage: initialLanguage,
      initialNativeLanguage: initialNativeLanguage,
      initialTopic: initialTopic,
      initialMaxStageSeats: initialMaxStageSeats,
      allowRoomSwitch: allowRoomSwitch,
    ),
  );
}

class CreateRoomSheet extends ConsumerStatefulWidget {
  const CreateRoomSheet({
    this.initialTitle,
    this.initialLanguage,
    this.initialNativeLanguage,
    this.initialTopic,
    this.initialMaxStageSeats,
    this.allowRoomSwitch = false,
    super.key,
  });

  final String? initialTitle;
  final String? initialLanguage;
  final String? initialNativeLanguage;
  final String? initialTopic;
  final int? initialMaxStageSeats;
  final bool allowRoomSwitch;

  @override
  ConsumerState<CreateRoomSheet> createState() => _CreateRoomSheetState();
}

class _CreateRoomSheetState extends ConsumerState<CreateRoomSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late String _selectedTopic;
  bool _submitting = false;
  bool _suggestionPrefilled = false;
  bool _settingsExpanded = false;
  bool _suggestionsExpanded = false;
  int _topicRotation = 0;
  int _swapRevision = 0;
  int _maxStageSeats = _defaultStageSeats;
  String? _practiceLanguage;
  String? _speakerLanguage;
  String? _submissionError;

  @override
  void initState() {
    super.initState();
    // A caller-supplied prefill (daily prompt, re-create) wins over the
    // persisted draft; a plain open restores the last unsent draft.
    final draft = _hasInitialValues ? null : _readDraft();
    _title = TextEditingController(
      text: widget.initialTitle ?? draft?['title'] as String? ?? '',
    );
    final initial =
        widget.initialTopic?.trim() ?? (draft?['topic'] as String?)?.trim();
    _selectedTopic = (initial != null && validRoomText(initial, roomTopicLimit))
        ? initial
        : defaultRoomTopic;
    final draftSeats = draft?['maxStageSeats'];
    _maxStageSeats = _validSeatCount(widget.initialMaxStageSeats)
        ? widget.initialMaxStageSeats!
        : _validSeatCount(draftSeats is int ? draftSeats : null)
        ? draftSeats as int
        : _defaultStageSeats;
    _practiceLanguage = _supportedCode(draft?['targetLanguage'] as String?);
    _speakerLanguage = _supportedCode(draft?['nativeLanguage'] as String?);
    _title.addListener(_saveDraft);
  }

  bool get _hasInitialValues =>
      widget.initialTitle != null ||
      widget.initialLanguage != null ||
      widget.initialNativeLanguage != null ||
      widget.initialTopic != null ||
      widget.initialMaxStageSeats != null;

  Map<String, dynamic>? _readDraft() {
    try {
      final raw = ref.read(localStoreProvider).readSync(_draftKey);
      final decoded = raw == null ? null : jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  void _saveDraft({bool force = false}) {
    if (_submitting && !force) return;
    unawaited(
      ref
          .read(localStoreProvider)
          .write(
            _draftKey,
            jsonEncode({
              'title': _title.text,
              'topic': _selectedTopic,
              'maxStageSeats': _maxStageSeats,
              'targetLanguage': _practiceLanguage,
              'nativeLanguage': _speakerLanguage,
            }),
          ),
    );
  }

  @override
  void dispose() {
    _title.removeListener(_saveDraft);
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(memberProfileProvider);
    final voice = ref.watch(liveVoiceProvider);
    return ListenableBuilder(
      listenable: voice,
      builder: (context, _) => _frame(
        context,
        profile.when(
          data: (value) => value == null
              ? _profileUnavailable(context)
              : _buildForm(context, value, voice),
          error: (error, _) => _profileError(context, error),
          loading: () => _loading(context),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context, Widget child) => AnimatedPadding(
    duration: SadaMotion.duration(context, SadaMotion.fast),
    curve: SadaMotion.spatialCurve,
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: LayoutBuilder(
      builder: (context, constraints) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(
            0.0,
            constraints.hasBoundedHeight
                ? constraints.maxHeight
                : MediaQuery.sizeOf(context).height * .92,
          ),
        ),
        child: child,
      ),
    ),
  );

  Widget _buildForm(
    BuildContext context,
    MemberProfile profile,
    LiveVoice voice,
  ) {
    final practiceLanguage = _practiceLanguageFor(profile);
    final speakerLanguage = _speakerLanguageFor(profile);
    final suggestion = _suggestionFor(profile, practiceLanguage);
    if (!_suggestionPrefilled &&
        _title.text.trim().isEmpty &&
        suggestion != null) {
      _suggestionPrefilled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _title.text.trim().isNotEmpty) return;
        _title.value = TextEditingValue(
          text: suggestion.topic,
          selection: TextSelection.collapsed(offset: suggestion.topic.length),
        );
      });
    }
    final roomId = voice.roomId;
    final isBusy = _submitting || voice.busy;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _header(context),
        if (widget.allowRoomSwitch && roomId != null)
          ListTile(
            contentPadding: const EdgeInsetsDirectional.symmetric(
              horizontal: Space.lg,
            ),
            leading: const Icon(Icons.graphic_eq),
            title: Text(
              voice.joined?.room.title ?? context.l.returnRoom,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              voice.micOn
                  ? context.l.micOn
                  : voice.reconnecting
                  ? context.l.reconnecting
                  : context.l.micOff,
            ),
            trailing: voice.micOn
                ? IconButton(
                    tooltip: context.l.mute,
                    icon: const Icon(Icons.mic),
                    onPressed: () => voice.microphone(false),
                  )
                : null,
          ),
        Flexible(
          fit: FlexFit.loose,
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsetsDirectional.fromSTEB(
                Space.lg,
                Space.xs,
                Space.lg,
                Space.md,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    key: const ValueKey('create-room-title'),
                    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                    controller: _title,
                    enabled: !isBusy,
                    maxLength: roomTitleLimit,
                    maxLengthEnforcement: MaxLengthEnforcement.none,
                    inputFormatters: const [
                      Utf16LengthFormatter(roomTitleLimit),
                    ],
                    maxLines: 2,
                    minLines: 1,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => setState(() => _submissionError = null),
                    onFieldSubmitted: (_) => _startRoom(
                      profile.id,
                      practiceLanguage,
                      speakerLanguage,
                    ),
                    validator: _validateTitle,
                    buildCounter: utf16Counter(_title, roomTitleLimit),
                    decoration: InputDecoration(
                      labelText: context.l.roomTopicTitle,
                      hintText: context.l.roomTopicHint,
                      suffixIcon: suggestion == null
                          ? null
                          : IconButton(
                              tooltip: context.l.needTopic,
                              isSelected: _suggestionsExpanded,
                              selectedIcon: const Icon(Icons.lightbulb),
                              icon: const Icon(Icons.lightbulb_outline),
                              onPressed: isBusy
                                  ? null
                                  : () => setState(
                                      () => _suggestionsExpanded =
                                          !_suggestionsExpanded,
                                    ),
                            ),
                    ),
                  ),
                  if (suggestion != null && _suggestionsExpanded) ...[
                    const SizedBox(height: Space.md),
                    ConversationStarterSuggestion(
                      title: context.l.needTopic,
                      conversationTitle: suggestion.topic,
                      isCurrentRoomTitle:
                          _title.text.trim() == suggestion.topic,
                      selectedLabel: context.l.conversationStarterUsedAsTitle,
                      useAsTitleLabel: context.l.useAsRoomTitle,
                      showAnotherLabel: context.l.showAnotherTopic,
                      onUseAsTitle: isBusy
                          ? null
                          : () => _useSuggestion(suggestion.topic),
                      onShowAnother: isBusy
                          ? null
                          : () => setState(() => _topicRotation++),
                    ),
                  ],
                  const SizedBox(height: Space.md),
                  LanguageExchangeChoices(
                    practiceLanguage: practiceLanguage,
                    speakerLanguage: speakerLanguage,
                    swapRevision: _swapRevision,
                    onChoosePractice: isBusy
                        ? null
                        : () => _openLanguagePicker(
                            profile,
                            practiceLanguage,
                            context.l.practiceLanguageRole,
                            _setPracticeLanguage,
                          ),
                    onChooseSpeaker: isBusy
                        ? null
                        : () => _openLanguagePicker(
                            profile,
                            speakerLanguage,
                            context.l.speakerLanguageRole,
                            _setSpeakerLanguage,
                          ),
                    onSwap: isBusy
                        ? null
                        : () =>
                              _swapLanguages(practiceLanguage, speakerLanguage),
                  ),
                  const SizedBox(height: Space.md),
                  _roomSettings(context, enabled: !isBusy),
                  if (_submissionError != null) ...[
                    const SizedBox(height: Space.sm),
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        _submissionError!,
                        style: TextStyle(color: context.colors.error),
                      ),
                    ),
                  ],
                  if (roomId != null) ...[
                    const SizedBox(height: Space.xs),
                    Text(
                      widget.allowRoomSwitch
                          ? context.l.createRoomSwitchDetails
                          : context.l.alreadyInRoom,
                      style: context.text.bodySmall?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        _footer(
          context,
          profile.id,
          practiceLanguage,
          speakerLanguage,
          voice,
          roomId,
          isBusy,
        ),
      ],
    );
  }

  Widget _roomSettings(BuildContext context, {required bool enabled}) {
    final topic = _selectedTopic;
    final topicOptions = roomTopicOptions.contains(topic)
        ? roomTopicOptions
        : [topic, ...roomTopicOptions];
    final localizedTopic = roomTopicLabel(context.l, topic);
    final summaryTopic = localizedTopic.runes.length > 26
        ? '${String.fromCharCodes(localizedTopic.runes.take(25))}…'
        : localizedTopic;
    final summary = context.l.roomCreationSettingsSummary(
      summaryTopic,
      _maxStageSeats,
    );
    final colors = context.colors;
    final settingsContent = _settingsExpanded
        ? Padding(
            padding: const EdgeInsets.fromLTRB(Space.md, 0, Space.md, Space.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _stageSeats(context, enabled: enabled),
                const SizedBox(height: Space.md),
                ExcludeSemantics(
                  child: Text(
                    context.l.createRoomTopic,
                    style: context.text.titleSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(height: Space.sm),
                Semantics(
                  label: context.l.createRoomTopic,
                  child: Wrap(
                    key: const ValueKey('create-room-topic'),
                    spacing: Space.xs,
                    runSpacing: Space.xs,
                    children: [
                      for (final option in topicOptions)
                        _topicChoice(context, option, enabled: enabled),
                    ],
                  ),
                ),
              ],
            ),
          )
        : const SizedBox.shrink();
    return Card.filled(
      color: colors.surfaceContainer,
      shape: SadaShapes.surface,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: _settingsExpanded,
            child: ListTile(
              key: const ValueKey('create-room-settings-toggle'),
              enabled: enabled,
              leading: Icon(Icons.tune, color: colors.primary),
              title: Text(
                context.l.roomSettings,
                style: context.text.titleSmall,
              ),
              subtitle: _settingsExpanded ? null : Text(summary),
              trailing: Icon(
                _settingsExpanded ? Icons.expand_less : Icons.expand_more,
              ),
              onTap: enabled ? _toggleRoomSettings : null,
            ),
          ),
          if (SadaMotion.shouldReduceMotion(context))
            settingsContent
          else
            AnimatedSize(
              alignment: Alignment.topCenter,
              duration: SadaMotion.emphasized,
              curve: SadaMotion.spatialCurve,
              child: settingsContent,
            ),
        ],
      ),
    );
  }

  void _toggleRoomSettings() =>
      setState(() => _settingsExpanded = !_settingsExpanded);

  Widget _topicChoice(
    BuildContext context,
    String topic, {
    required bool enabled,
  }) {
    final colors = context.colors;
    final (icon, accent) = roomTopicStyle(topic);
    final selected = topic == _selectedTopic;
    return ChoiceChip(
      key: ValueKey('create-room-topic-$topic'),
      label: Text(roomTopicLabel(context.l, topic)),
      avatar: selected
          ? null
          : ExcludeSemantics(
              child: Icon(icon, size: 18, color: accent.colors(colors).ink),
            ),
      selected: selected,
      showCheckmark: true,
      selectedColor: colors.primaryContainer,
      backgroundColor: colors.surfaceContainerLowest,
      labelStyle: TextStyle(
        color: selected ? colors.onPrimaryContainer : colors.onSurface,
      ),
      shape: selected ? SadaShapes.pill : SadaShapes.small,
      chipAnimationStyle: SadaMotion.shouldReduceMotion(context)
          ? ChipAnimationStyle(
              enableAnimation: AnimationStyle.noAnimation,
              selectAnimation: AnimationStyle.noAnimation,
              avatarDrawerAnimation: AnimationStyle.noAnimation,
            )
          : null,
      side: BorderSide.none,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      onSelected: enabled
          ? (_) {
              if (selected) return;
              HapticFeedback.selectionClick();
              setState(() => _selectedTopic = topic);
              _saveDraft();
            }
          : null,
    );
  }

  void _setStageSeats(int seats) {
    if (_submitting || !_validSeatCount(seats) || seats == _maxStageSeats) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _maxStageSeats = seats);
    _saveDraft();
  }

  Widget _stageSeats(BuildContext context, {required bool enabled}) {
    final colors = context.colors;
    final number = MaterialLocalizations.of(context).formatDecimal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(context.l.roomStageSeats, style: context.text.titleSmall),
        ),
        Text(
          context.l.stageSeatsIncludingYou,
          style: context.text.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: Space.xs),
        Row(
          key: const ValueKey('create-room-stage-seats'),
          children: [
            IconButton.filledTonal(
              key: const ValueKey('create-room-seats-decrement'),
              tooltip: context.l.removeStageSeat,
              onPressed: enabled && _maxStageSeats > _minStageSeats
                  ? () => _setStageSeats(_maxStageSeats - 1)
                  : null,
              icon: const Icon(Icons.remove),
            ),
            Expanded(
              child: Semantics(
                liveRegion: true,
                label: context.l.chooseStageSeats(_maxStageSeats),
                child: Text(
                  number(_maxStageSeats),
                  key: const ValueKey('create-room-seat-value'),
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium,
                ),
              ),
            ),
            IconButton.filledTonal(
              key: const ValueKey('create-room-seats-increment'),
              tooltip: context.l.addStageSeat,
              onPressed: enabled && _maxStageSeats < _maxStageSeatsLimit
                  ? () => _setStageSeats(_maxStageSeats + 1)
                  : null,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
      ],
    );
  }

  Widget _header(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(
      Space.lg,
      Space.xs,
      Space.sm,
      0,
    ),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(context.l.startARoom, style: context.text.sheetTitle),
          ),
        ),
        IconButton.filledTonal(
          style: IconButton.styleFrom(
            backgroundColor: context.colors.surfaceContainer,
            foregroundColor: context.colors.onSurfaceVariant,
            minimumSize: const Size.square(Space.xxxxl),
          ),
          tooltip: context.l.close,
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
  );

  Widget _footer(
    BuildContext context,
    String myId,
    String practiceLanguage,
    String speakerLanguage,
    LiveVoice voice,
    String? roomId,
    bool isBusy,
  ) {
    // A user decision may still be pending while the form is locked.
    final opening = voice.busy || (_submitting && roomId == null);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Space.lg,
        Space.xs,
        Space.lg,
        Space.sm,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: roomId != null && !widget.allowRoomSwitch
              ? FilledButton.tonal(
                  style: context.tonalActionStyle,
                  onPressed: () => Navigator.pop(context, roomId),
                  child: Text(context.l.returnRoom),
                )
              : FilledButton(
                  style: ButtonStyle(
                    minimumSize: const WidgetStatePropertyAll(Size(0, 56)),
                    animationDuration: SadaMotion.shouldReduceMotion(context)
                        ? Duration.zero
                        : null,
                  ),
                  onPressed: isBusy
                      ? null
                      : () =>
                            _startRoom(myId, practiceLanguage, speakerLanguage),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (opening)
                        SizedBox.square(
                          dimension: 18,
                          child: SadaLoadingIndicator(
                            strokeWidth: 2,
                            color: context.colors.onSurfaceVariant,
                          ),
                        )
                      else
                        const Icon(Icons.graphic_eq),
                      const SizedBox(width: Space.sm),
                      Flexible(
                        child: Text(
                          opening
                              ? context.l.startingRoom
                              : roomId == null
                              ? context.l.startRoomAction
                              : context.l.createRoomSwitchAction,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _loading(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _header(context),
      const Padding(
        padding: EdgeInsets.all(Space.xxl),
        child: SadaLoadingIndicator(showLabel: true, expressive: true),
      ),
    ],
  );

  Widget _profileUnavailable(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _header(context),
      Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: RequestFeedback(
          StateError(context.l.profileUnavailable),
          () => ref.invalidate(memberProfileProvider),
        ),
      ),
    ],
  );

  Widget _profileError(BuildContext context, Object error) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      _header(context),
      Padding(
        padding: const EdgeInsets.all(Space.lg),
        child: RequestFeedback(
          error,
          () => ref.invalidate(memberProfileProvider),
        ),
      ),
    ],
  );

  String? _validateTitle(String? value) {
    final title = value?.trim() ?? '';
    if (title.length > roomTitleLimit) return context.l.roomTextTooLong;
    if (!validRoomText(title, roomTitleLimit)) {
      return context.l.startRoomTitleRequired;
    }
    return null;
  }

  String _practiceLanguageFor(MemberProfile profile) {
    final selected =
        _practiceLanguage ?? _supportedCode(widget.initialLanguage);
    if (selected != null) return selected;
    final learning = profile.learning
        .map(_supportedCode)
        .whereType<String>()
        .firstOrNull;
    if (learning != null) return learning;
    return _uiLanguage;
  }

  String _speakerLanguageFor(MemberProfile profile) =>
      _speakerLanguage ??
      _supportedCode(widget.initialNativeLanguage) ??
      _supportedCode(profile.nativeLanguage) ??
      _uiLanguage;

  /// Last-resort default: the current UI language, shown explicitly in the
  /// language choices above rather than silently assuming English/Spanish.
  String get _uiLanguage =>
      _supportedCode(Localizations.localeOf(context).languageCode) ?? 'en';

  String? _supportedCode(String? code) {
    if (code == null) return null;
    final normalized = baseLanguageCode(code);
    return languageByCode.containsKey(normalized) ? normalized : null;
  }

  DailyConversationPrompt? _suggestionFor(
    MemberProfile profile,
    String practiceLanguage,
  ) {
    final suggestions = DailyConversationPrompt.suggestionsForLanguage(
      practiceLanguage,
      interests: profile.details.interests,
      learningObjectives: profile.details.learningObjectives,
      rotation: _topicRotation,
      count: 1,
    );
    if (suggestions.isEmpty ||
        suggestions.first.topicLanguage != baseLanguageCode(practiceLanguage)) {
      return null;
    }
    return suggestions.first;
  }

  Future<void> _openLanguagePicker(
    MemberProfile profile,
    String selectedLanguage,
    String title,
    ValueChanged<String> onSelected,
  ) async {
    FocusScope.of(context).unfocus();
    await showLanguagePicker(
      context,
      title: title,
      selectedLanguage: selectedLanguage,
      preferredLanguages: [
        ...profile.learning,
        profile.nativeLanguage,
        ...profile.nativeLanguages,
      ],
      onSelected: (value) {
        if (value != null && mounted) {
          setState(() {
            onSelected(value);
            _submissionError = null;
          });
        }
      },
    );
  }

  void _setPracticeLanguage(String code) {
    _practiceLanguage = code;
    _saveDraft();
  }

  void _setSpeakerLanguage(String code) {
    _speakerLanguage = code;
    _saveDraft();
  }

  void _swapLanguages(String practiceLanguage, String speakerLanguage) {
    setState(() {
      _swapRevision++;
      _practiceLanguage = speakerLanguage;
      _speakerLanguage = practiceLanguage;
      _submissionError = null;
    });
    _saveDraft();
  }

  void _useSuggestion(String topic) {
    _title.value = TextEditingValue(
      text: topic,
      selection: TextSelection.collapsed(offset: topic.length),
    );
    setState(() => _submissionError = null);
  }

  Future<void> _startRoom(
    String myId,
    String practiceLanguage,
    String speakerLanguage,
  ) async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    final title = _title.text.trim();
    final topic = _selectedTopic;
    if (!_title.value.composing.isCollapsed ||
        !validRoomDetails(title, topic)) {
      return;
    }
    FocusScope.of(context).unfocus();
    final voice = ref.read(liveVoiceProvider);
    final activeRoomId = voice.roomId;
    if (activeRoomId != null && !widget.allowRoomSwitch) {
      setState(() => _submissionError = context.l.alreadyInRoom);
      return;
    }
    if (voice.busy) return;
    setState(() {
      _submitting = true;
      _submissionError = null;
    });
    try {
      if (activeRoomId != null) {
        final agreed = await confirmAction(
          context,
          context.l.leaveConfirm,
          description: context.l.createRoomSwitchDetails,
          isDestructive: true,
          action: context.l.createRoomSwitchAction,
        );
        if (!agreed || !mounted) return;
        if (voice.roomId != activeRoomId) return;
        final left = await leaveLiveRoom(context, voice, myId);
        if (!mounted || !left) return;
      }
      final id = await voice.create(
        title: title,
        topic: topic,
        targetLanguage: practiceLanguage,
        nativeLanguage: speakerLanguage,
        maxStageSeats: _maxStageSeats,
      );
      if (id != null) {
        // Keep last settings so the next create is two taps: open, Start.
        _saveDraft(force: true);
      }
      if (mounted && id != null) Navigator.pop(context, id);
      if (mounted && id == null && voice.roomId == null) {
        setState(() => _submissionError = context.l.roomStartFailed);
      }
    } catch (_) {
      if (mounted) setState(() => _submissionError = context.l.roomStartFailed);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  bool _validSeatCount(int? value) =>
      value != null && value >= _minStageSeats && value <= _maxStageSeatsLimit;
}
