import 'package:flutter/services.dart';
import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';
import 'package:sadafm_mobile/features/rooms/models/room_text_constraints.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/language_correction_card.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_comment_input.dart';

class RoomCorrectionDraft {
  const RoomCorrectionDraft(this.corrected, this.explanation);
  final String corrected;
  final String? explanation;
}

class RoomCorrectionComposer extends StatefulWidget {
  const RoomCorrectionComposer({
    required this.original,
    required this.canSubmit,
    required this.onSubmit,
    super.key,
  });
  final String original;
  final bool canSubmit;
  final Future<bool> Function(RoomCorrectionDraft draft) onSubmit;

  @override
  State<RoomCorrectionComposer> createState() => _RoomCorrectionComposerState();
}

class _RoomCorrectionComposerState extends State<RoomCorrectionComposer> {
  late final _corrected = TextEditingController.fromValue(
    TextEditingValue(
      text: widget.original,
      selection: TextSelection.collapsed(offset: widget.original.length),
    ),
  );
  late final _explanation = TextEditingController();
  final _tipFocus = FocusNode(debugLabel: 'Room correction tip');
  bool _showTip = false;
  bool _submitting = false;
  bool _failed = false;

  String get _draft => _corrected.text.trim();

  bool get _hasChange =>
      validRoomText(_draft, roomCommentLimit) &&
      _draft != widget.original.trim();
  bool get _validTip => validRoomText(
    _explanation.text,
    roomCorrectionTipLimit,
    allowEmpty: true,
  );

  bool get _canSend =>
      _hasChange &&
      _validTip &&
      validRoomText(widget.original, roomCommentLimit) &&
      _corrected.value.composing.isCollapsed &&
      _explanation.value.composing.isCollapsed &&
      widget.canSubmit &&
      !_submitting;

  @override
  void initState() {
    super.initState();
    _corrected.addListener(_editorChanged);
    _explanation.addListener(_editorChanged);
  }

  void _editorChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _corrected.dispose();
    _explanation.dispose();
    _tipFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_canSend) return;
    setState(() {
      _submitting = true;
      _failed = false;
    });
    final submitted = await widget.onSubmit(
      RoomCorrectionDraft(
        _draft,
        _explanation.text.trim().isEmpty ? null : _explanation.text.trim(),
      ),
    );
    if (!mounted) return;
    if (submitted) {
      Navigator.pop(context);
    } else {
      setState(() {
        _submitting = false;
        _failed = true;
      });
    }
  }

  void _addTip() {
    setState(() => _showTip = true);
    _tipFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final palette = SadaAccent.lavender.colors(context.colors);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final keyboard = inset > 0;
    final sentenceShape = BorderRadius.circular(SadaRadii.surface);
    final sheet = PopScope<Object?>(
      canPop: !keyboard,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && keyboard) dismissRoomKeyboard();
      },
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(bottom: inset),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              Space.lg,
              Space.sm,
              Space.lg,
              Space.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: Space.sm,
              children: [
                Row(
                  spacing: Space.sm,
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          context.l.suggestCorrection,
                          style: context.text.roomSheetTitle,
                        ),
                      ),
                    ),
                    IconButton.filledTonal(
                      tooltip: context.l.close,
                      style: IconButton.styleFrom(
                        backgroundColor: context.colors.surfaceContainerHigh,
                        foregroundColor: context.colors.onSurfaceVariant,
                      ),
                      onPressed: () => Navigator.pop(context),
                      constraints: const BoxConstraints.tightFor(
                        width: Space.xxxxl,
                        height: Space.xxxxl,
                      ),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                TextField(
                  key: const ValueKey('room-correction-text'),
                  controller: _corrected,
                  autofocus: true,
                  readOnly: _submitting,
                  maxLength: roomCommentLimit,
                  maxLengthEnforcement: MaxLengthEnforcement.none,
                  inputFormatters: const [
                    Utf16LengthFormatter(roomCommentLimit),
                  ],
                  buildCounter: utf16Counter(_corrected, roomCommentLimit),
                  minLines: 1,
                  maxLines: 4,
                  style: context.text.bodyMedium?.copyWith(
                    color: palette.onContainer,
                  ),
                  cursorColor: palette.ink,
                  textCapitalization: TextCapitalization.sentences,
                  textDirection: _direction(_draft),
                  onChanged: (_) => setState(() => _failed = false),
                  decoration: InputDecoration(
                    labelText: context.l.correctedSentence,
                    errorText:
                        _draft.isEmpty ||
                            validRoomText(_draft, roomCommentLimit)
                        ? null
                        : _draft.length > roomCommentLimit
                        ? context.l.roomTextTooLong
                        : context.l.profileVisibleText,
                    floatingLabelStyle: TextStyle(color: palette.ink),
                    filled: true,
                    fillColor: palette.container,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: sentenceShape,
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: sentenceShape,
                      borderSide: BorderSide(color: palette.ink, width: 2),
                    ),
                  ),
                ),
                if (_showTip)
                  TextField(
                    style: context.text.bodyMedium,
                    key: const ValueKey('room-correction-tip'),
                    controller: _explanation,
                    focusNode: _tipFocus,
                    readOnly: _submitting,
                    maxLength: roomCorrectionTipLimit,
                    maxLengthEnforcement: MaxLengthEnforcement.none,
                    inputFormatters: const [
                      Utf16LengthFormatter(roomCorrectionTipLimit),
                    ],
                    buildCounter: utf16Counter(
                      _explanation,
                      roomCorrectionTipLimit,
                    ),
                    minLines: 1,
                    maxLines: 2,
                    textCapitalization: TextCapitalization.sentences,
                    textDirection: _direction(_explanation.text),
                    onChanged: (_) => setState(() => _failed = false),
                    decoration: InputDecoration(
                      labelText: context.l.correctionExplanation,
                      errorText: _validTip
                          ? null
                          : _explanation.text.trim().length >
                                roomCorrectionTipLimit
                          ? context.l.roomTextTooLong
                          : context.l.roomTextOptionalVisible,
                    ),
                  )
                else
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      key: const ValueKey('room-correction-add-tip'),
                      style: TextButton.styleFrom(
                        minimumSize: const Size.square(Space.xxxxl),
                        foregroundColor: palette.ink,
                        animationDuration: SadaMotion.duration(
                          context,
                          SadaMotion.fast,
                        ),
                      ).copyWith(shape: SadaShapes.press(context)),
                      onPressed: _submitting ? null : _addTip,
                      child: Text(context.l.roomCorrectionAddTip),
                    ),
                  ),
                if (_hasChange)
                  LanguageCorrectionCard(
                    title: context.l.correctionPreview,
                    original: widget.original,
                    corrected: _draft,
                  ),
                if (_failed)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      context.l.requestFailed,
                      style: TextStyle(color: context.colors.error),
                    ),
                  ),
                Row(
                  spacing: Space.xs,
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, Space.xxxxl + Space.sm),
                          sizeVariant: ButtonSizeVariant.medium,
                          shapeVariant: ButtonShapeVariant.round,
                          animationDuration: SadaMotion.duration(
                            context,
                            SadaMotion.fast,
                          ),
                        ),
                        onPressed: _canSend ? _submit : null,
                        child: _submitting
                            ? SizedBox.square(
                                dimension: 18,
                                child: SadaLoadingIndicator(
                                  strokeWidth: 2,
                                  semanticsLabel: context.l.sendCorrection,
                                ),
                              )
                            : Text(
                                context.l.sendCorrection,
                                textAlign: TextAlign.center,
                              ),
                      ),
                    ),
                    if (keyboard) const RoomHideKeyboardButton(),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return RoomKeyboardOutsideTap(enabled: keyboard, child: sheet);
  }

  TextDirection? _direction(String text) => text.isEmpty
      ? null
      : Bidi.detectRtlDirectionality(text)
      ? TextDirection.rtl
      : TextDirection.ltr;
}
