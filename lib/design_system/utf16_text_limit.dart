import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Java's @Size validates UTF-16 code units, while Flutter's built-in
/// maxLength counts graphemes. Respect the API without breaking emoji or IME.
class Utf16LengthFormatter extends TextInputFormatter {
  const Utf16LengthFormatter(this.limit);
  final int limit;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.length <= limit ||
        (newValue.composing.isValid && !newValue.composing.isCollapsed)) {
      return newValue;
    }
    var end = 0;
    for (final grapheme in newValue.text.characters) {
      if (end + grapheme.length > limit) break;
      end += grapheme.length;
    }
    return TextEditingValue(
      text: newValue.text.substring(0, end),
      selection: newValue.selection.isValid
          ? TextSelection(
              baseOffset: newValue.selection.baseOffset.clamp(0, end),
              extentOffset: newValue.selection.extentOffset.clamp(0, end),
            )
          : TextSelection.collapsed(offset: end),
    );
  }
}

/// SearchBar has no input formatter in the installed Material UI package.
/// Bound committed text without replacing an in-progress IME composition.
String? committedUtf16Input(TextEditingController controller, int limit) {
  final value = controller.value;
  if (value.isComposingRangeValid && !value.composing.isCollapsed) return null;
  final bounded = Utf16LengthFormatter(limit).formatEditUpdate(value, value);
  if (bounded != value) controller.value = bounded;
  return bounded.text;
}

/// Native TextField counter showing the units actually validated by Java.
InputCounterWidgetBuilder utf16Counter(
  TextEditingController controller,
  int limit,
) =>
    (
      context, {
      required currentLength,
      required isFocused,
      required maxLength,
    }) {
      return utf16CountText(context, controller.text.length, limit);
    };

/// Also used by native Cupertino dialogs which have no Material counter.
Widget? utf16CountText(BuildContext context, int count, int limit) {
  if (count < limit * .9) return null;
  final local = MaterialLocalizations.of(context);
  return Semantics(
    label: local.remainingTextFieldCharacterCount(
      (limit - count).clamp(0, limit),
    ),
    child: ExcludeSemantics(
      child: Text(
        '${local.formatDecimal(count)}/${local.formatDecimal(limit)}',
        style: count > limit
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
    ),
  );
}
