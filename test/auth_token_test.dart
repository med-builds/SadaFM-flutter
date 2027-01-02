import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/core/auth/auth_token.dart';
import 'package:sadafm_mobile/core/config/app_config.dart';

const _claim = SadaAuthConstants.userIdClaim;
const _id = '031bb716-c5fa-47e3-bf55-65ca4134fda3';

String _token(Map<String, Object?> claims) =>
    'header.${base64Url.encode(utf8.encode(jsonEncode(claims))).replaceAll('=', '')}.signature';

void main() {
  test('uses the backend UUID, not the Auth0 subject', () {
    expect(
      requireSadaUserId(
        'DPoP',
        _token({
          'sub': 'google-oauth2|example',
          'cnf': {'jkt': 'thumbprint'},
          _claim: _id,
        }),
        _claim,
      ),
      _id,
    );
  });

  test('rejects Bearer tokens even if the body contains a binding', () {
    expect(
      () => requireSadaUserId(
        'Bearer',
        _token({
          'cnf': {'jkt': 'thumbprint'},
          _claim: _id,
        }),
        _claim,
      ),
      throwsStateError,
    );
  });

  test('rejects missing key binding, missing UUID and malformed tokens', () {
    for (final token in [
      _token({_claim: _id}),
      _token({
        'cnf': {'jkt': ''},
        _claim: _id,
      }),
      _token({
        'cnf': {'jkt': 'thumbprint'},
      }),
      _token({
        'cnf': {'jkt': 'thumbprint'},
        _claim: 'auth0|example',
      }),
      _token({'cnf': 'bad', _claim: _id}),
      'not-a-token',
    ]) {
      expect(() => requireSadaUserId('DPoP', token, _claim), throwsStateError);
    }
  });

  test('credentials can only be sent to configured HTTPS API origins', () {
    final config = AppConfig.fromEnvironment();
    expect(
      config.isTrustedApiUri(Uri.parse('https://sadafm.com/api/v1/users/me')),
      isTrue,
    );
    for (final url in [
      'https://sadafm.com.evil.example/api/v1/users/me',
      'https://evil.example/api/v1/users/me',
      'http://sadafm.com/api/v1/users/me',
      'https://evil.example@sadafm.com/api/v1/users/me',
      'https://sadafm.com/other',
      'https://sadafm.com:8443/api/v1/users/me',
    ]) {
      expect(config.isTrustedApiUri(Uri.parse(url)), isFalse, reason: url);
    }
  });
}
