/// Match the service's visible-character and UTF-16 size checks. Do not
/// normalize or rewrite the user's draft; the server owns final NFC/sanitizing.
final _unwanted = RegExp(
  r'(?![\u200C\u200D])[\p{Cc}\p{Cf}]|[\u115F\u1160\u180E\u2800\u3164\uFFA0]',
  unicode: true,
);
final _visible = RegExp(r'[\p{L}\p{N}\p{M}\p{P}\p{S}]', unicode: true);

String activityComparableText(String value) =>
    value.replaceAll(_unwanted, '').trim().toLowerCase();

bool hasVisibleActivityText(String value) =>
    _visible.hasMatch(activityComparableText(value));

bool validActivityText(String value, int limit) =>
    value.trim().length <= limit && hasVisibleActivityText(value);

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
