import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/design_system/resume_gate.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/models/profile_edit_values.dart';

void main() {
  test('resume gate allows first refresh, then gates by elapsed time', () {
    final gate = SadaResumeGate(minInterval: const Duration(seconds: 60));
    final start = DateTime(2027, 1, 2, 12);
    expect(gate.shouldRefresh(start), isTrue);
    gate.markRefreshed(start);
    expect(gate.shouldRefresh(start.add(const Duration(seconds: 59))), isFalse);
    expect(gate.shouldRefresh(start.add(const Duration(seconds: 60))), isTrue);
  });

  test('avatar policy resolves https only and keys by full URL', () {
    final origin = Uri.parse('https://sadafm.com');
    expect(
      SadaAvatarCachePolicy.resolve('/avatars/a.png?v=2', origin).toString(),
      'https://sadafm.com/avatars/a.png?v=2',
    );
    expect(
      SadaAvatarCachePolicy.resolve(
        '/avatars/a.png',
        Uri.parse('http://sadafm.com'),
      ),
      isNull,
    );
    expect(
      SadaAvatarCachePolicy.resolve('http://example.com/a.png', origin),
      isNull,
    );
    expect(SadaAvatarCachePolicy.resolve('', origin), isNull);
    expect(
      SadaAvatarCachePolicy.cacheKey(
        Uri.parse('https://sadafm.com/avatars/a.png?v=2'),
      ),
      isNot(
        SadaAvatarCachePolicy.cacheKey(
          Uri.parse('https://sadafm.com/avatars/a.png?v=3'),
        ),
      ),
    );
  });

  test('country is a draft edit field; clearing sends empty code', () {
    const member = MemberProfile(
      'me',
      'Me',
      'me',
      'en',
      [],
      '',
      null,
      countryCode: 'ma',
    );
    final baseline = ProfileEditValues.fromMember(member);
    expect(baseline.countryCode, 'MA');
    final cleared = ProfileEditValues(
      baseline.id,
      baseline.name,
      baseline.bio,
      baseline.username,
      baseline.details,
    );
    expect(cleared.changesFrom(baseline), {'countryCode': ''});
    // Restored drafts from before the country field default to no country.
    final restored = ProfileEditValues.fromJson({
      'id': 'me',
      'displayName': 'Me',
      'bio': '',
      'username': 'me',
    });
    expect(restored.countryCode, '');
  });
}
