/// The Java services reject text containing only control/format/filler
/// characters. Preserve ZWJ/ZWNJ and leave NFC normalization to the server.
final _unwanted = RegExp(
  r'(?![\u200C\u200D])[\p{Cc}\p{Cf}]|[\u115F\u1160\u180E\u2800\u3164\uFFA0]',
  unicode: true,
);
final _visible = RegExp(r'[\p{L}\p{N}\p{M}\p{P}\p{S}]', unicode: true);

String comparableSingleLineText(String value) =>
    value.replaceAll(_unwanted, '').trim().toLowerCase();

bool hasVisibleText(String value) =>
    _visible.hasMatch(value.replaceAll(_unwanted, ''));
