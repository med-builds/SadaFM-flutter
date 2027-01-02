import 'package:flag/flag.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/language_picker.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

class DiscoveryLanguageFilters extends StatelessWidget {
  const DiscoveryLanguageFilters({
    required this.languages,
    required this.selectedLanguage,
    required this.onSelected,
    required this.onMore,
    super.key,
  });

  final List<String> languages;
  final String? selectedLanguage;
  final ValueChanged<String?> onSelected;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final visibleLanguages = [
      if (selectedLanguage != null && !languages.contains(selectedLanguage))
        selectedLanguage!,
      ...languages,
    ];
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: Space.xs,
              children: [
                _LanguageChoice(
                  key: const ValueKey('discovery-language-all'),
                  label: context.l.all,
                  selected: selectedLanguage == null,
                  onSelected: () => onSelected(null),
                ),
                for (final code in visibleLanguages)
                  _LanguageChoice(
                    key: ValueKey('discovery-language-$code'),
                    label: languageLabel(context, code),
                    flagCountryCode: languageFlagCountryCodeFor(code),
                    selected: selectedLanguage == code,
                    onSelected: () => onSelected(code),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(width: Space.md),
        // Web: tonal pill "Languages" pinned outside the scroll row;
        // icon-only below 416dp.
        if (MediaQuery.sizeOf(context).width < 416)
          IconButton.filledTonal(
            onPressed: onMore,
            tooltip: context.l.moreLanguages,
            constraints: const BoxConstraints(
              minWidth: Space.xxxxl,
              minHeight: Space.xxxxl,
            ),
            icon: const Icon(Icons.translate),
          )
        else
          Tooltip(
            message: context.l.moreLanguages,
            child: FilledButton.tonalIcon(
              onPressed: onMore,
              style: FilledButton.styleFrom(
                minimumSize: const Size(Space.xxxxl, Space.xxxxl),
                padding: const EdgeInsets.symmetric(horizontal: Space.md),
                shape: SadaShapes.pill,
              ),
              icon: const Icon(Icons.translate),
              label: Text(context.l.languages),
            ),
          ),
      ],
    );
  }
}

/// Flutter documents ChoiceChip as the single-select filter chip. Keep the
/// SDK's keyboard focus, checked state, touch target and interaction feedback.
class _LanguageChoice extends StatelessWidget {
  const _LanguageChoice({
    required this.label,
    required this.selected,
    required this.onSelected,
    this.flagCountryCode,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;
  final String? flagCountryCode;

  @override
  Widget build(BuildContext context) {
    final flagCode = flagCountryCode;
    final reduceMotion = SadaMotion.shouldReduceMotion(context);
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      showCheckmark: true,
      // Material 3 Expressive uses distinct selected and unselected shapes.
      shape: SadaShapes.pill,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      avatar: flagCode == null
          ? null
          : ExcludeSemantics(
              child: Flag.fromString(
                flagCode.toLowerCase(),
                width: 16,
                height: 12,
                fit: BoxFit.fill,
                borderRadius: 2,
              ),
            ),
      // Selection/checkmark motion on the shared tokens (the content
      // fade-through itself is driven by the discovery list); Reduce
      // Motion keeps the checked state with no movement.
      chipAnimationStyle: reduceMotion
          ? ChipAnimationStyle(
              enableAnimation: AnimationStyle.noAnimation,
              selectAnimation: AnimationStyle.noAnimation,
              avatarDrawerAnimation: AnimationStyle.noAnimation,
            )
          : ChipAnimationStyle(
              enableAnimation: AnimationStyle(
                duration: SadaMotion.fast,
                curve: SadaMotion.standardDecelerate,
              ),
              selectAnimation: AnimationStyle(
                duration: SadaMotion.standard,
                reverseDuration: SadaMotion.standard,
                curve: SadaMotion.emphasizedDecelerate,
                reverseCurve: SadaMotion.emphasizedAccelerate,
              ),
              avatarDrawerAnimation: AnimationStyle(
                duration: SadaMotion.standard,
                reverseDuration: SadaMotion.standard,
                curve: SadaMotion.emphasizedDecelerate,
                reverseCurve: SadaMotion.emphasizedAccelerate,
              ),
            ),
    );
  }
}

Future<void> showDiscoveryLanguagePicker(
  BuildContext context, {
  required String? selectedLanguage,
  required ValueChanged<String?> onSelected,
  Iterable<String> preferredLanguages = const [],
}) => showLanguagePicker(
  context,
  selectedLanguage: selectedLanguage,
  onSelected: onSelected,
  preferredLanguages: preferredLanguages,
  allowAll: true,
);
