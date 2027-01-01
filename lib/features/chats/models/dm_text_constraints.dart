import 'package:sadafm_mobile/core/text/visible_text.dart';

const chatTextLimit = 1000;
const chatCorrectionLimit = 300;
const chatReportLimit = 64;

/// The current DM backend stores single-line text. Preserve word boundaries
/// when pasting or entering multiple lines, rather than letting Java strip
/// newline/tab characters and concatenate words. NFC remains server-owned.
String dmSingleLine(String value) => value
    .replaceAll(RegExp(r'\r\n|[\r\n\t\v\f\u0085\u2028\u2029]'), ' ')
    .trim();

bool validDmText(String value, int limit) =>
    value.trim().length <= limit && hasVisibleText(value);
