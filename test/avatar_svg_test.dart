import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/features/notifications/presentation/widgets/cached_avatar.dart';

void main() {
  test('preset SVG avatar URLs are detected', () {
    expect(
      SadaAvatarCachePolicy.isSvg(
        Uri.parse('https://sadafm.com/avatars/preset-1.svg'),
      ),
      isTrue,
    );
    expect(
      SadaAvatarCachePolicy.isSvg(
        Uri.parse('https://sadafm.com/api/v1/users/x/avatar/123'),
      ),
      isFalse,
    );
  });

  testWidgets('PersonAvatar renders preset SVG, not blank/initial only', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light,
        home: const Scaffold(
          body: PersonAvatar(
            'Jilali',
            imageUrl: '/avatars/preset-1.svg',
            imageOrigin: null,
          ),
        ),
      ),
    );
    // Relative without origin cannot resolve: initial fallback.
    expect(find.text('J'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light,
        home: Scaffold(
          body: PersonAvatar(
            'Jilali',
            imageUrl: '/avatars/preset-1.svg',
            imageOrigin: Uri.parse('https://sadafm.com'),
          ),
        ),
      ),
    );
    expect(find.byType(SvgPicture), findsOneWidget);
  });

  testWidgets('CachedAvatar preset SVG uses SVG renderer', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light,
        home: Scaffold(
          body: CachedAvatar(
            'Mido',
            imageUrl: '/avatars/preset-2.svg',
            imageOrigin: Uri.parse('https://sadafm.com'),
          ),
        ),
      ),
    );
    // While bytes load, PersonAvatar fallback already renders the SVG
    // (network) instead of a blank circle.
    expect(find.byType(SvgPicture), findsOneWidget);
  });
}
