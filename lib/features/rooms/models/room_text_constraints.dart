import 'package:sadafm_mobile/core/text/visible_text.dart';

const roomTitleLimit = 80;
const roomTopicLimit = 255;
const roomCommentLimit = 500;
const roomCorrectionTipLimit = 200;

/// Limits apply to UTF-16 code units, not grapheme clusters. The server
/// remains responsible for NFC normalization and removing control characters.
bool validRoomText(String value, int limit, {bool allowEmpty = false}) {
  final text = value.trim();
  return text.length <= limit &&
      (allowEmpty && text.isEmpty || hasVisibleText(text));
}

bool validRoomDetails(String title, String topic) =>
    validRoomText(title, roomTitleLimit) &&
    validRoomText(topic, roomTopicLimit, allowEmpty: true);
