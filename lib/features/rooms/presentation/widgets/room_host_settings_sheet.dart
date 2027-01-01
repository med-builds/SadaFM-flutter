import 'package:flutter/services.dart';
import 'package:sadafm_mobile/design_system/utf16_text_limit.dart';
import 'package:sadafm_mobile/features/rooms/models/room_text_constraints.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_session_sheet.dart';
import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

class RoomHostSettingsSheet extends StatefulWidget {
  const RoomHostSettingsSheet({
    super.key,
    required this.title,
    required this.topic,
    required this.maxStageSeats,
    this.seatChoices = const [2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12],
    required this.onSave,
  });

  final String title;
  final String? topic;
  final int maxStageSeats;
  final List<int> seatChoices;
  final Future<void> Function(String title, String topic, int maxStageSeats)
  onSave;

  @override
  State<RoomHostSettingsSheet> createState() => _RoomHostSettingsSheetState();
}

class _RoomHostSettingsSheetState extends State<RoomHostSettingsSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _topic;
  late int _maxStageSeats;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: widget.title);
    _topic = TextEditingController(text: widget.topic);
    _maxStageSeats = widget.maxStageSeats;
  }

  @override
  void dispose() {
    _title.dispose();
    _topic.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy ||
        !_formKey.currentState!.validate() ||
        !_title.value.composing.isCollapsed ||
        !_topic.value.composing.isCollapsed) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(
        _title.text.trim(),
        _topic.text.trim(),
        _maxStageSeats,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = context.l.roomSettingsFailed;
        });
      }
    }
  }

  String? _validate(String? value, int limit, {bool optional = false}) {
    final text = (value ?? '').trim();
    if (text.length > limit) return context.l.roomTextTooLong;
    if (validRoomText(text, limit, allowEmpty: optional)) return null;
    return optional
        ? context.l.roomTextOptionalVisible
        : context.l.roomTitleRequired;
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        controller: roomSheetScrollController(context),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.fromLTRB(
          Space.lg,
          Space.sm,
          Space.lg,
          Space.lg + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        context.l.roomSettings,
                        style: context.text.roomSheetTitle,
                      ),
                    ),
                  ),
                  if (roomSheetScrollController(context) == null)
                    IconButton(
                      tooltip: context.l.close,
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                key: const ValueKey('room-settings-title'),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _title,
                enabled: !_busy,
                maxLength: roomTitleLimit,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                inputFormatters: const [Utf16LengthFormatter(roomTitleLimit)],
                buildCounter: utf16Counter(_title, roomTitleLimit),
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: context.l.roomTitle),
                validator: (value) => _validate(value, roomTitleLimit),
              ),
              const SizedBox(height: Space.md),
              TextFormField(
                key: const ValueKey('room-settings-topic'),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                controller: _topic,
                enabled: !_busy,
                maxLength: roomTopicLimit,
                maxLengthEnforcement: MaxLengthEnforcement.none,
                inputFormatters: const [Utf16LengthFormatter(roomTopicLimit)],
                buildCounter: utf16Counter(_topic, roomTopicLimit),
                validator: (value) =>
                    _validate(value, roomTopicLimit, optional: true),
                minLines: 1,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: context.l.roomTopic),
              ),
              const SizedBox(height: Space.md),
              DropdownMenuFormField<int>(
                key: const ValueKey('room-settings-seats'),
                enabled: !_busy,
                initialSelection: _maxStageSeats,
                label: Text(context.l.stageSeats),
                expandedInsets: EdgeInsets.zero,
                inputDecorationTheme: Theme.of(context).inputDecorationTheme,
                selectOnly: true,
                enableSearch: false,
                requestFocusOnTap: false,
                menuHeight: 280,
                dropdownMenuEntries: [
                  for (final seats in widget.seatChoices)
                    DropdownMenuEntry(
                      value: seats,
                      label: MaterialLocalizations.of(context)
                          .formatDecimal(seats),
                    ),
                ],
                onSelected: (value) {
                  if (value != null) setState(() => _maxStageSeats = value);
                },
              ),
              if (_error case final error?) ...[
                const SizedBox(height: Space.md),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    error,
                    style: TextStyle(color: context.colors.error),
                  ),
                ),
              ],
              const SizedBox(height: Space.page),
              FilledButton(
                key: const ValueKey('room-settings-save'),
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: SadaLoadingIndicator(strokeWidth: 2),
                      )
                    : Text(context.l.saveChanges),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
