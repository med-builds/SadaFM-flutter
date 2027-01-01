import 'package:sadafm_mobile/core/text/visible_text.dart';

/// Match the service's visible-character and UTF-16 size checks without
/// rewriting a draft. The server owns final normalization and sanitizing.
String activityComparableText(String value) => comparableSingleLineText(value);

bool hasVisibleActivityText(String value) => hasVisibleText(value);

bool validActivityText(String value, int limit) =>
    value.trim().length <= limit && hasVisibleText(value);

/// The backend has a stricter minimum for Hot Seat and a longer poll maximum.
List<int> activityDurationChoices(String mode) => switch (mode) {
  'HOT_SEAT' => const [60, 120, 180, 300],
  'POLL' => const [15, 30, 60, 120, 180, 300, 600],
  'QUIZ_ROUND' || 'WORD_CHALLENGE' => const [15, 30, 60, 120, 180, 300],
  _ => const [],
};

bool validActivityDuration(Object? mode, Object? seconds) {
  if (seconds == null) return true;
  if (seconds is! int) return false;
  final choices = mode is String
      ? activityDurationChoices(mode)
      : const <int>[];
  return choices.isNotEmpty &&
      seconds >= choices.first &&
      seconds <= choices.last;
}

const truthsStatementLimit = 140;

bool validTruthsStatements(List<String> statements, int? oddIndex) =>
    statements.length == 3 &&
    oddIndex != null &&
    oddIndex >= 0 &&
    oddIndex < 3 &&
    statements.every(
      (statement) => validActivityText(statement, truthsStatementLimit),
    );
