import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/http/api_error.dart';
import '../providers/rooms_controller.dart';

const _defaultTopic = 'Just chatting';
const _defaultMaxStageSeats = 8;
const _minStageSeats = 2;
const _maxStageSeatsLimit = 12;
const _seatPresets = [4, 6, 8, 12];
const _maxTitleLength = 80;
const _maxTopicLength = 255;

final class _LanguageEntry {
  const _LanguageEntry(this.code, this.name, this.nativeName);

  final String code;
  final String name;
  final String nativeName;
}

const _languageCatalog = <_LanguageEntry>[
  _LanguageEntry('en', 'English', 'English'),
  _LanguageEntry('es', 'Spanish', 'Español'),
  _LanguageEntry('fr', 'French', 'Français'),
  _LanguageEntry('ar', 'Arabic', 'العربية'),
  _LanguageEntry('ja', 'Japanese', '日本語'),
  _LanguageEntry('ko', 'Korean', '한국어'),
  _LanguageEntry('de', 'German', 'Deutsch'),
  _LanguageEntry('pt', 'Portuguese', 'Português'),
  _LanguageEntry('it', 'Italian', 'Italiano'),
  _LanguageEntry('zh', 'Chinese', '中文'),
  _LanguageEntry('tr', 'Turkish', 'Türkçe'),
  _LanguageEntry('ru', 'Russian', 'Русский'),
  _LanguageEntry('hi', 'Hindi', 'हिन्दी'),
  _LanguageEntry('nl', 'Dutch', 'Nederlands'),
  _LanguageEntry('id', 'Indonesian', 'Bahasa Indonesia'),
  _LanguageEntry('pl', 'Polish', 'Polski'),
  _LanguageEntry('sv', 'Swedish', 'Svenska'),
  _LanguageEntry('uk', 'Ukrainian', 'Українська'),
  _LanguageEntry('vi', 'Vietnamese', 'Tiếng Việt'),
  _LanguageEntry('th', 'Thai', 'ไทย'),
  _LanguageEntry('fa', 'Persian', 'فارسی'),
  _LanguageEntry('he', 'Hebrew', 'עברית'),
  _LanguageEntry('el', 'Greek', 'Ελληνικά'),
  _LanguageEntry('ro', 'Romanian', 'Română'),
  _LanguageEntry('cs', 'Czech', 'Čeština'),
  _LanguageEntry('hu', 'Hungarian', 'Magyar'),
  _LanguageEntry('da', 'Danish', 'Dansk'),
  _LanguageEntry('fi', 'Finnish', 'Suomi'),
  _LanguageEntry('no', 'Norwegian', 'Norsk'),
  _LanguageEntry('bn', 'Bengali', 'বাংলা'),
  _LanguageEntry('ur', 'Urdu', 'اردو'),
  _LanguageEntry('sw', 'Swahili', 'Kiswahili'),
];

_LanguageEntry _findLanguage(String code) {
  final normalized = code.toLowerCase();
  for (final entry in _languageCatalog) {
    if (entry.code == normalized) return entry;
  }
  return _LanguageEntry(normalized, code.toUpperCase(), code.toUpperCase());
}

String _defaultRoomTitleForLanguage(String code) {
  final match = _findLanguage(code);
  return '${match.name} practice';
}


/// Returns the display name for a language code (e.g. `'es'` -> `'Spanish'`).
String languageDisplayName(String code) => _findLanguage(code).name;

/// Presents the shared searchable language picker sheet.
Future<String?> showLanguagePickerSheet(
  BuildContext context, {
  required String title,
  required String selectedCode,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => _LanguagePickerSheet(
      title: title,
      selectedCode: selectedCode,
    ),
  );
}

/// Presents the web-parity "Start a room" modal bottom sheet.
/// Returns the created room ID on success, or `null` if dismissed.
Future<String?> showStartRoomSheet(
  BuildContext context, {
  String initialTargetLanguage = 'es',
  String initialNativeLanguage = 'en',
  String? initialTitle,
  String? initialTopic,
  int initialMaxStageSeats = _defaultMaxStageSeats,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (_) => StartRoomSheet(
      initialTargetLanguage: initialTargetLanguage,
      initialNativeLanguage: initialNativeLanguage,
      initialTitle: initialTitle,
      initialTopic: initialTopic,
      initialMaxStageSeats: initialMaxStageSeats,
    ),
  );
}

/// Modal bottom sheet matching SadaFM web's `StartRoomDialog` layout and behavior.
final class StartRoomSheet extends ConsumerStatefulWidget {
  const StartRoomSheet({
    super.key,
    this.initialTargetLanguage = 'es',
    this.initialNativeLanguage = 'en',
    this.initialTitle,
    this.initialTopic,
    this.initialMaxStageSeats = _defaultMaxStageSeats,
  });

  final String initialTargetLanguage;
  final String initialNativeLanguage;
  final String? initialTitle;
  final String? initialTopic;
  final int initialMaxStageSeats;

  @override
  ConsumerState<StartRoomSheet> createState() => _StartRoomSheetState();
}

final class _StartRoomSheetState extends ConsumerState<StartRoomSheet> {
  late final TextEditingController _titleController;
  late final TextEditingController _topicController;
  late String _targetLanguage;
  late String _nativeLanguage;
  late int _maxStageSeats;
  late bool _titleCustomized;

  bool _showMoreOptions = false;
  bool _submitting = false;
  int _swapTurns = 0;
  String? _titleError;
  String? _topicError;
  String? _submitError;

  @override
  void initState() {
    super.initState();
    _targetLanguage = widget.initialTargetLanguage;
    _nativeLanguage = widget.initialNativeLanguage;
    _maxStageSeats =
        widget.initialMaxStageSeats.clamp(_minStageSeats, _maxStageSeatsLimit);
    final providedTitle = widget.initialTitle?.trim() ?? '';
    _titleCustomized = providedTitle.isNotEmpty;
    _titleController = TextEditingController(
      text: providedTitle.isNotEmpty
          ? providedTitle
          : _defaultRoomTitleForLanguage(_targetLanguage),
    );
    final providedTopic = widget.initialTopic?.trim() ?? '';
    _topicController = TextEditingController(
      text: providedTopic.isNotEmpty ? providedTopic : _defaultTopic,
    );
  }

  @override
  void dispose() {
    _titleController.dispose();
    _topicController.dispose();
    super.dispose();
  }

  String get _moreSummary {
    final raw = _topicController.text.trim();
    final cleanTopic = raw.isEmpty ? _defaultTopic : raw;
    final shortTopic = cleanTopic.length > 26
        ? '${cleanTopic.substring(0, 25)}…'
        : cleanTopic;
    return '$shortTopic · $_maxStageSeats seats';
  }

  bool get _hasValidForm => _validateTitle() == null && _validateTopic() == null;

  String? _validateTitle() {
    final title = _titleController.text.trim();
    if (title.isEmpty) return 'Give the room a title.';
    if (title.length > _maxTitleLength) return 'Max $_maxTitleLength characters.';
    return null;
  }

  String? _validateTopic() {
    final raw = _topicController.text;
    if (raw.isNotEmpty && raw.trim().isEmpty) {
      return 'Write a topic or leave it blank.';
    }
    if (raw.trim().length > _maxTopicLength) {
      return 'Max $_maxTopicLength characters.';
    }
    return null;
  }

  void _onTitleChanged(String _) {
    _titleCustomized = true;
    final nextError = _validateTitle();
    if (nextError != _titleError || _submitError != null) {
      setState(() {
        _titleError = nextError;
        _submitError = null;
      });
    }
  }

  void _onTopicChanged(String _) {
    final nextError = _validateTopic();
    setState(() {
      _topicError = nextError;
      _submitError = null;
    });
  }

  void _setSeats(int seats) {
    if (_submitting || seats < _minStageSeats || seats > _maxStageSeatsLimit) return;
    HapticFeedback.selectionClick();
    setState(() => _maxStageSeats = seats);
  }

  void _swapLanguages() {
    if (_submitting) return;
    HapticFeedback.selectionClick();
    setState(() {
      _swapTurns += 1;
      final nextTarget = _nativeLanguage;
      final nextNative = _targetLanguage;
      _targetLanguage = nextTarget;
      _nativeLanguage = nextNative;
      if (!_titleCustomized) {
        _titleController.text = _defaultRoomTitleForLanguage(nextTarget);
        _titleError = _validateTitle();
      }
    });
  }

  Future<void> _pickLanguage({required bool isTarget}) async {
    if (_submitting) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _LanguagePickerSheet(
        title: isTarget ? 'I want to practise' : 'For speakers of',
        selectedCode: isTarget ? _targetLanguage : _nativeLanguage,
      ),
    );
    if (selected == null || !mounted) return;
    setState(() {
      if (isTarget) {
        _targetLanguage = selected;
        if (!_titleCustomized) {
          _titleController.text = _defaultRoomTitleForLanguage(selected);
          _titleError = _validateTitle();
        }
      } else {
        _nativeLanguage = selected;
      }
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final titleErr = _validateTitle();
    final topicErr = _validateTopic();
    if (titleErr != null || topicErr != null) {
      setState(() {
        _titleError = titleErr;
        _topicError = topicErr;
        if (topicErr != null) _showMoreOptions = true;
      });
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _titleError = null;
      _topicError = null;
      _submitError = null;
    });

    final title = _titleController.text.trim();
    final rawTopic = _topicController.text.trim();
    final topic = rawTopic.isEmpty ? _defaultTopic : rawTopic;

    try {
      final createdId = await ref
          .read(roomsControllerProvider.notifier)
          .createAndJoinRoom(
            title: title,
            targetLanguage: _targetLanguage,
            nativeLanguage: _nativeLanguage,
            topic: topic,
            maxStageSeats: _maxStageSeats,
          );
      if (mounted) {
        Navigator.of(context).pop(createdId);
      }
    } catch (error) {
      if (!mounted) return;
      final failure = describeHttpFailure(error, "Couldn't create room.");
      setState(() {
        _submitting = false;
        _submitError = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final text = theme.textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final target = _findLanguage(_targetLanguage);
    final native = _findLanguage(_nativeLanguage);

    return PopScope(
      canPop: !_submitting,
      child: Material(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsetsDirectional.only(bottom: bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Header
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 18, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Start a room',
                          style: text.titleLarge?.copyWith(
                            fontWeight: FontWeight.w500,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: IconButton(
                            onPressed: _submitting
                                ? null
                                : () => Navigator.of(context).pop(),
                            tooltip: 'Close',
                            style: IconButton.styleFrom(
                              backgroundColor: scheme.surfaceContainerHigh,
                              foregroundColor: scheme.onSurface,
                              minimumSize: const Size(48, 48),
                            ),
                            icon: const Icon(Icons.close, size: 20),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Scrollable body
                Flexible(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 8),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Room title outlined input
                        TextField(
                          controller: _titleController,
                          enabled: !_submitting,
                          textDirection: TextDirection.ltr,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          maxLength: _maxTitleLength,
                          onChanged: _onTitleChanged,
                          style: text.bodyLarge?.copyWith(
                            color: scheme.onSurface,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Room title*',
                            errorText: _titleError,
                            counterText: '',
                            filled: false,
                            contentPadding:
                                const EdgeInsetsDirectional.fromSTEB(
                              16,
                              16,
                              16,
                              16,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: scheme.outline),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: scheme.outline),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(
                                color: scheme.primary,
                                width: 1.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Language pair container
                        Container(
                          padding: const EdgeInsetsDirectional.all(10),
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Expanded(
                                      child: _LanguagePairCard(
                                        label: 'I want to practise',
                                        code: target.code.toUpperCase(),
                                        languageName: target.name,
                                        backgroundColor:
                                            scheme.primaryContainer,
                                        foregroundColor:
                                            scheme.onPrimaryContainer,
                                        enabled: !_submitting,
                                        onTap: () =>
                                            _pickLanguage(isTarget: true),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsetsDirectional
                                          .symmetric(horizontal: 6),
                                      child: Center(
                                        child: IconButton(
                                          onPressed: _submitting
                                              ? null
                                              : _swapLanguages,
                                          tooltip: 'Swap languages',
                                          style: IconButton.styleFrom(
                                            backgroundColor: scheme.primary,
                                            foregroundColor: scheme.onPrimary,
                                            disabledBackgroundColor:
                                                scheme.surfaceContainerHigh,
                                            disabledForegroundColor:
                                                scheme.onSurfaceVariant,
                                            minimumSize: const Size(48, 48),
                                            maximumSize: const Size(48, 48),
                                          ),
                                          icon: AnimatedRotation(
                                            turns: _swapTurns * 0.5,
                                            duration: const Duration(
                                              milliseconds: 260,
                                            ),
                                            curve: Curves.easeOutCubic,
                                            child: const Icon(
                                              Icons.swap_horiz,
                                              size: 24,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: _LanguagePairCard(
                                        label: 'For speakers of',
                                        code: native.code.toUpperCase(),
                                        languageName: native.name,
                                        backgroundColor:
                                            scheme.secondaryContainer,
                                        foregroundColor:
                                            scheme.onSecondaryContainer,
                                        enabled: !_submitting,
                                        onTap: () =>
                                            _pickLanguage(isTarget: false),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Practise ${target.name} with ${native.name} speakers',
                                textAlign: TextAlign.center,
                                style: text.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Expandable Room settings card
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainer,
                            borderRadius: BorderRadius.circular(
                              _showMoreOptions ? 24 : 20,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              InkWell(
                                onTap: _submitting
                                    ? null
                                    : () {
                                        HapticFeedback.selectionClick();
                                        setState(
                                          () => _showMoreOptions =
                                              !_showMoreOptions,
                                        );
                                      },
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(minHeight: 56),
                                  child: Padding(
                                    padding:
                                        const EdgeInsetsDirectional.fromSTEB(
                                      16,
                                      12,
                                      14,
                                      12,
                                    ),
                                    child: Row(
                                      children: [
                                        Icon(
                                          Icons.tune,
                                          size: 22,
                                          color: scheme.primary,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                'Room settings',
                                                style:
                                                    text.titleSmall?.copyWith(
                                                  color: scheme.onSurface,
                                                ),
                                              ),
                                              if (!_showMoreOptions) ...[
                                                const SizedBox(height: 2),
                                                Text(
                                                  _moreSummary,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style:
                                                      text.bodySmall?.copyWith(
                                                    color:
                                                        scheme.onSurfaceVariant,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                        Icon(
                                          _showMoreOptions
                                              ? Icons.expand_less
                                              : Icons.expand_more,
                                          color: scheme.onSurface,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              AnimatedSize(
                                duration: const Duration(milliseconds: 240),
                                curve: Curves.easeOutCubic,
                                alignment: AlignmentDirectional.topCenter,
                                child: _showMoreOptions
                                    ? _buildSettingsPanel(scheme, text)
                                    : const SizedBox(width: double.infinity),
                              ),
                              if (!_showMoreOptions && _topicError != null)
                                Padding(
                                  padding:
                                      const EdgeInsetsDirectional.fromSTEB(
                                    16,
                                    0,
                                    16,
                                    14,
                                  ),
                                  child: Text(
                                    'Check the room topic in settings.',
                                    style: text.bodySmall?.copyWith(
                                      color: scheme.error,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),

                        if (_submitError != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            _submitError!,
                            style: text.bodySmall?.copyWith(
                              color: scheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Sticky Open room pill button
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 10, 20, 18),
                  child: SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: FilledButton(
                      onPressed:
                          _submitting || !_hasValidForm ? null : _submit,
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        shape: const StadiumBorder(),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (_submitting)
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: scheme.onPrimary,
                              ),
                            )
                          else
                            const Icon(Icons.graphic_eq, size: 22),
                          const SizedBox(width: 10),
                          Text(
                            _submitting ? 'Opening…' : 'Open room',
                            style: text.titleSmall?.copyWith(
                              color: scheme.onPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSettingsPanel(ColorScheme scheme, TextTheme text) {
    return Container(
      margin: const EdgeInsetsDirectional.symmetric(horizontal: 16),
      padding: const EdgeInsetsDirectional.only(top: 14, bottom: 16),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Topic',
            style: text.titleSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _topicController,
            enabled: !_submitting,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            maxLength: _maxTopicLength,
            onChanged: _onTopicChanged,
            style: text.bodyLarge?.copyWith(color: scheme.onSurface),
            decoration: InputDecoration(
              errorText: _topicError,
              counterText: '',
              filled: false,
              contentPadding:
                  const EdgeInsetsDirectional.fromSTEB(20, 14, 20, 14),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide(color: scheme.outline),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide(color: scheme.outline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: BorderSide(color: scheme.primary, width: 1.5),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Stage seats stepper row
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Stage seats',
                      style: text.titleSmall?.copyWith(
                        color: scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Including you',
                      style: text.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsetsDirectional.all(4),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StepperCircleButton(
                      icon: Icons.remove,
                      tooltip: 'Remove a stage seat',
                      enabled: !_submitting && _maxStageSeats > _minStageSeats,
                      onPressed: () => _setSeats(_maxStageSeats - 1),
                    ),
                    SizedBox(
                      width: 48,
                      child: Text(
                        '$_maxStageSeats',
                        textAlign: TextAlign.center,
                        style: text.titleLarge?.copyWith(
                          color: scheme.onSurface,
                          fontWeight: FontWeight.w600,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    _StepperCircleButton(
                      icon: Icons.add,
                      tooltip: 'Add a stage seat',
                      enabled: !_submitting && _maxStageSeats < _maxStageSeatsLimit,
                      onPressed: () => _setSeats(_maxStageSeats + 1),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Preset seat circles
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final seat in _seatPresets)
                _SeatPresetButton(
                  seats: seat,
                  selected: _maxStageSeats == seat,
                  enabled: !_submitting,
                  onTap: () => _setSeats(seat),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

final class _LanguagePairCard extends StatelessWidget {
  const _LanguagePairCard({
    required this.label,
    required this.code,
    required this.languageName,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final String code;
  final String languageName;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 120),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(14, 16, 14, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  label,
                  style: text.labelMedium?.copyWith(
                    color: foregroundColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      code,
                      textDirection: TextDirection.ltr,
                      style: text.headlineSmall?.copyWith(
                        color: foregroundColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      languageName,
                      style: text.titleMedium?.copyWith(
                        color: foregroundColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

final class _StepperCircleButton extends StatelessWidget {
  const _StepperCircleButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      onPressed: enabled ? onPressed : null,
      tooltip: tooltip,
      style: IconButton.styleFrom(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        disabledBackgroundColor: scheme.surfaceContainerHigh,
        disabledForegroundColor:
            scheme.onSurfaceVariant.withValues(alpha: 0.55),
        minimumSize: const Size(48, 48),
        maximumSize: const Size(48, 48),
      ),
      icon: Icon(icon, size: 22),
    );
  }
}

final class _SeatPresetButton extends StatelessWidget {
  const _SeatPresetButton({
    required this.seats,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final int seats;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      selected: selected,
      label: '$seats stage seats',
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Center(
              child: Text(
                '$seats',
                style: text.titleSmall?.copyWith(
                  color:
                      selected ? scheme.onPrimaryContainer : scheme.primary,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _LanguagePickerSheet extends StatefulWidget {
  const _LanguagePickerSheet({
    required this.title,
    required this.selectedCode,
  });

  final String title;
  final String selectedCode;

  @override
  State<_LanguagePickerSheet> createState() => _LanguagePickerSheetState();
}

final class _LanguagePickerSheetState extends State<_LanguagePickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_LanguageEntry> get _filteredLanguages {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return _languageCatalog;
    return _languageCatalog.where((lang) {
      return lang.name.toLowerCase().contains(q) ||
          lang.nativeName.toLowerCase().contains(q) ||
          lang.code.toLowerCase().contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final items = _filteredLanguages;

    return FractionallySizedBox(
      heightFactor: 0.82,
      child: Material(
        color: scheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        clipBehavior: Clip.antiAlias,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsetsDirectional.only(bottom: bottomInset),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(widget.title, style: text.titleLarge),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        tooltip: 'Close',
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 12),
                  child: TextField(
                    controller: _searchController,
                    autofocus: false,
                    textInputAction: TextInputAction.search,
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: 'Language, native name, or code…',
                      filled: true,
                      fillColor: scheme.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(999),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            'No languages match your search.',
                            style: text.bodyMedium?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final lang = items[index];
                            final selected =
                                lang.code == widget.selectedCode.toLowerCase();
                            return ListTile(
                              selected: selected,
                              leading: CircleAvatar(
                                backgroundColor: selected
                                    ? scheme.primaryContainer
                                    : scheme.surfaceContainerHigh,
                                foregroundColor: selected
                                    ? scheme.onPrimaryContainer
                                    : scheme.onSurface,
                                child: Text(
                                  lang.code.toUpperCase(),
                                  style: text.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              title: Text(lang.name),
                              subtitle: lang.nativeName != lang.name
                                  ? Text(lang.nativeName)
                                  : null,
                              trailing: selected
                                  ? Icon(Icons.check, color: scheme.primary)
                                  : null,
                              onTap: () =>
                                  Navigator.of(context).pop(lang.code),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
