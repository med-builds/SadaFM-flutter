import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/primary_action.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_attention.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_input_constraints.dart';
import 'package:sadafm_mobile/features/engagements/presentation/providers/live_activity_actions.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';

/// A waiting round from another client is completed, not replaced.
class TruthsStatementEditor extends ConsumerStatefulWidget {
  const TruthsStatementEditor({
    required this.voice,
    required this.room,
    required this.me,
    super.key,
  });
  final LiveVoice voice;
  final JoinedRoom room;
  final String me;

  @override
  ConsumerState<TruthsStatementEditor> createState() =>
      _TruthsStatementEditorState();
}

class _TruthsStatementEditorState extends ConsumerState<TruthsStatementEditor> {
  final _form = GlobalKey<FormState>();
  late final _roomId = widget.room.room.id;
  late final _activityId = widget.room.activity!['id'] as String;
  late final _actorId = widget.me;
  late final List<TextEditingController> _fields;
  int? _oddIndex;
  bool _sending = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final draft = widget.voice.truthsDraft;
    final sameRound =
        draft?.roomId == _roomId &&
        draft?.activityId == _activityId &&
        draft?.actorId == _actorId;
    _fields = List.generate(
      3,
      (i) => TextEditingController(text: sameRound ? draft!.statements[i] : ''),
    );
    _oddIndex = sameRound ? draft!.oddIndex : null;
  }

  bool get _currentRound {
    final current = widget.voice.joined;
    return widget.voice.roomId == _roomId &&
        current?.room.id == _roomId &&
        current?.activity?['id'] == _activityId &&
        current != null &&
        awaitingTruthsStatements(current);
  }

  bool get _ready =>
      _currentRound &&
      widget.voice.connected &&
      widget.voice.fresh &&
      !widget.voice.busy &&
      canSubmitTruthsStatements(widget.voice.joined!, _actorId);

  void _saveDraft() {
    if (!_currentRound) return;
    widget.voice.truthsDraft = (
      roomId: _roomId,
      activityId: _activityId,
      actorId: _actorId,
      statements: _fields.map((field) => field.text).toList(),
      oddIndex: _oddIndex,
    );
    if (_failed) setState(() => _failed = false);
  }

  Future<void> _submit() async {
    if (!_ready ||
        _sending ||
        !_form.currentState!.validate() ||
        _fields.any(
          (field) =>
              field.value.isComposingRangeValid &&
              !field.value.composing.isCollapsed,
        )) {
      return;
    }
    setState(() {
      _sending = true;
      _failed = false;
    });
    final confirmed = await ref
        .read(liveActivityActionsProvider(widget.voice))
        .submitTruths(
          _activityId,
          _actorId,
          _fields.map((field) => field.text).toList(),
          _oddIndex!,
        );
    if (!mounted) return;
    setState(() {
      _sending = false;
      _failed = !confirmed;
    });
  }

  @override
  void dispose() {
    for (final field in _fields) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _ready && !_sending;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.sm,
        children: [
          for (var i = 0; i < 3; i++)
            TextFormField(
              key: ValueKey('truths-statement-$i'),
              controller: _fields[i],
              enabled: enabled,
              textCapitalization: TextCapitalization.sentences,
              maxLength: truthsStatementLimit,
              maxLengthEnforcement: MaxLengthEnforcement.none,
              inputFormatters: const [
                Utf16LengthFormatter(truthsStatementLimit),
              ],
              buildCounter: utf16Counter(_fields[i], truthsStatementLimit),
              minLines: 1,
              maxLines: 2,
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              decoration: InputDecoration(
                labelText: context.l.statementNumber(i + 1),
              ),
              validator: (value) =>
                  validActivityText(value ?? '', truthsStatementLimit)
                  ? null
                  : (value ?? '').trim().length > truthsStatementLimit
                  ? context.l.roomTextTooLong
                  : context.l.requiredField,
              onChanged: (_) => _saveDraft(),
            ),
          DropdownButtonFormField<int>(
            key: const ValueKey('truths-odd-index'),
            initialValue: _oddIndex,
            isExpanded: true,
            autovalidateMode: AutovalidateMode.onUserInteractionIfError,
            decoration: InputDecoration(labelText: context.l.oddStatement),
            items: [
              for (var i = 0; i < 3; i++)
                DropdownMenuItem(
                  value: i,
                  child: Text(context.l.statementNumber(i + 1)),
                ),
            ],
            validator: (value) => value == null ? context.l.chooseOption : null,
            onChanged: enabled
                ? (value) {
                    setState(() => _oddIndex = value);
                    _saveDraft();
                  }
                : null,
          ),
          if (_failed)
            Semantics(
              liveRegion: true,
              child: Text(
                context.l.requestFailed,
                style: TextStyle(color: context.colors.error),
              ),
            ),
          SadaPrimaryAction(
            key: const ValueKey('truths-publish'),
            label: context.l.activityTruthsSubmit,
            compact: true,
            busy: _sending,
            onPressed: enabled ? _submit : null,
          ),
        ],
      ),
    );
  }
}
