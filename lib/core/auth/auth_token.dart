import 'dart:convert';

/// Reads the backend's UUID from the access token for display/state scoping.
/// This is not JWT signature verification: the API validates the token and DPoP.
String requireSadaUserId(
  String tokenType,
  String accessToken,
  String userIdClaim,
) {
  try {
    if (tokenType.toLowerCase() != 'dpop') throw const FormatException();
    final parts = accessToken.split('.');
    if (parts.length != 3) throw const FormatException();
    final claims = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    if (claims is! Map<String, dynamic>) throw const FormatException();
    final cnf = claims['cnf'];
    final id = claims[userIdClaim];
    if (cnf is! Map<String, dynamic> ||
        cnf['jkt'] is! String ||
        (cnf['jkt'] as String).isEmpty ||
        id is! String ||
        !RegExp(
          r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
        ).hasMatch(id)) {
      throw const FormatException();
    }
    return id;
  } catch (_) {
    throw StateError('Auth0 did not issue a DPoP-bound SadaFM account token.');
  }
}
