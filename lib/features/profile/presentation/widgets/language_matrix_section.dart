import 'package:sadafm_mobile/design_system/loading_indicator.dart';
import 'package:sadafm_mobile/features/profile/models/language_matrix.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/language_picker.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/profile_languages.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart' show languageCodes;
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_language_tile.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/language_level_sheet.dart';

class LanguageMatrixSection extends ConsumerStatefulWidget {
  const LanguageMatrixSection({
    required this.userId,
    this.editable = false,
    this.readOnlyMatrix,
    super.key,
  });

  final String userId;
  final bool editable;
  final LanguageMatrix? readOnlyMatrix;

  @override
  ConsumerState<LanguageMatrixSection> createState() =>
      _LanguageMatrixSectionState();
}

class _LanguageMatrixSectionState extends ConsumerState<LanguageMatrixSection> {
  static const _removeAction = 'remove-language';
  static const _levels = ['BEGINNER', 'INTERMEDIATE', 'ADVANCED', 'FLUENT'];
  final Set<String> pending = {};

  Future<void> _addLanguage() async {
    final matrix = ref
        .read(profileLanguagesProvider(widget.userId))
        .asData
        ?.value;
    if (matrix == null || !matrix.canAddLearning || pending.isNotEmpty) return;
    final existing = {
      ...matrix.nativeLanguages,
      for (final entry in matrix.learningLanguages) entry.languageCode,
    };
    final available = languageCodes.where((code) => !existing.contains(code));
    String? code;
    await showLanguagePicker(
      context,
      title: context.l.addLanguage,
      selectedLanguage: null,
      allowedLanguages: available,
      onSelected: (language) => code = language,
    );
    final selectedCode = code;
    if (selectedCode == null || !mounted) return;
    await _mutate(
      selectedCode,
      () => ref.read(memberProfileProvider.notifier).addLearning(selectedCode),
    );
  }

  Future<void> _manageLanguage(String code, String current) async {
    if (pending.isNotEmpty) return;
    final next = await showLanguageLevelSheet(
      context,
      language: code,
      current: current,
      levels: _levels,
      removeValue: _removeAction,
    );
    if (!mounted || next == null || next == current) return;
    if (next == _removeAction) {
      await _removeLanguage(code, current);
    } else {
      await _updateLevel(code, next, current);
    }
  }

  Future<void> _updateLevel(String code, String level, String current) =>
      _mutate(
        code,
        () => ref
            .read(memberProfileProvider.notifier)
            .addLearning(code, proficiencyLevel: level, expectedLevel: current),
      );

  Future<void> _removeLanguage(String code, String current) => _mutate(
    code,
    () => ref
        .read(memberProfileProvider.notifier)
        .removeLearning(code, expectedLevel: current),
  );

  Future<void> _mutate(String code, Future<void> Function() action) async {
    if (pending.isNotEmpty) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => pending.add(code));
    Object? failure;
    try {
      await action();
    } catch (error) {
      failure = error;
    } finally {
      if (mounted) {
        // The confirmed matrix is already published by the controller.
        // No second network read is required after a successful write.
        setState(() => pending.remove(code));
      }
    }
    if (failure != null && mounted) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            failure is LanguageChangeConflict
                ? context.l.profileLanguagesChanged
                : requestMessage(context, failure),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(context.l.languages, style: context.text.sectionTitle),
      ),
      const SizedBox(height: Space.sm),
      (widget.editable || widget.readOnlyMatrix == null
              ? ref.watch(profileLanguagesProvider(widget.userId))
              : AsyncData(widget.readOnlyMatrix!))
          .when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: Space.md),
              child: Center(child: SadaLoadingIndicator(showLabel: true)),
            ),
            error: (error, _) => RequestFeedback(
              error,
              () => ref.invalidate(profileLanguagesProvider(widget.userId)),
            ),
            data: (matrix) {
              final paired =
                  matrix.nativeLanguages.length == 1 &&
                  matrix.learningLanguages.length == 1;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: paired ? Space.xxs : Space.xs,
                children: [
                  for (final code in matrix.nativeLanguages)
                    ProfileLanguageTile(
                      code: code,
                      paired: paired,
                      ownerLayout: widget.editable,
                    ),
                  if (matrix.learningLanguages.isNotEmpty)
                    ProfileLearningTiles(
                      ownerLayout: widget.editable,
                      tiles: [
                        for (final entry in matrix.learningLanguages)
                          ProfileLanguageTile(
                            code: entry.languageCode,
                            level: entry.proficiencyLevel,
                            paired: paired,
                            ownerLayout: widget.editable,
                            busy: pending.contains(entry.languageCode),
                            onManage: widget.editable && pending.isEmpty
                                ? () => _manageLanguage(
                                    entry.languageCode,
                                    entry.proficiencyLevel,
                                  )
                                : null,
                          ),
                      ],
                    ),
                  if (matrix.learningLanguages.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Space.sm),
                      child: Text(context.l.noLearningLanguages),
                    ),
                  if (widget.editable &&
                      matrix.canAddLearning &&
                      languageCodes.any(
                        (code) =>
                            !matrix.nativeLanguages.contains(code) &&
                            !matrix.learningLanguages.any(
                              (entry) => entry.languageCode == code,
                            ),
                      ))
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ProfileAddLanguageButton(
                        onPressed: pending.isEmpty ? _addLanguage : null,
                        label: context.l.addLanguage,
                      ),
                    ),
                ],
              );
            },
          ),
    ],
  );
}
