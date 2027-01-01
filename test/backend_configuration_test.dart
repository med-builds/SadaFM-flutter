import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';

void main() {
  test('backend-only defaults use the approved production gateway', () {
    const config = MobileConfiguration.environment();
    if (!const bool.hasEnvironment('USER_API_ORIGIN')) {
      expect(config.userOrigin, 'https://sadafm.com');
    }
    if (!const bool.hasEnvironment('LIVE_API_ORIGIN')) {
      expect(config.roomOrigin, 'https://sadafm.com');
    }
    if (!const bool.hasEnvironment('AUTH0_NATIVE_CLIENT_ID')) {
      expect(config.configured, isFalse);
    }
  });
  test('missing or placeholder native client ID fails closed', () {
    for (final id in ['', 'YOUR_NATIVE_CLIENT_ID', '   ']) {
      final config = MobileConfiguration(
        'dev-fffl5f080xabhazz.us.auth0.com',
        id,
        'https://api.jtalk.app',
        'https://sadafm.com',
        'https://sadafm.com',
      );
      expect(config.configured, isFalse);
    }
  });
}
