import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/profile/models/language_matrix.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/profile_languages.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/account_profile_view.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_language_tile.dart';
import 'package:sadafm_mobile/features/profile/presentation/widgets/profile_live_room_card.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

void main() {
  testWidgets('owner learning tiles can share a row on wide layouts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(
          body: Center(
            child: SizedBox(
              width: 500,
              child: ProfileLearningTiles(
                ownerLayout: true,
                tiles: [
                  ProfileLanguageTile(
                    code: 'en',
                    level: 'intermediate',
                    ownerLayout: true,
                  ),
                  ProfileLanguageTile(
                    code: 'fr',
                    level: 'beginner',
                    ownerLayout: true,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final tiles = find.byType(ProfileLanguageTile);
    expect(tester.getTopLeft(tiles.first).dy, tester.getTopLeft(tiles.last).dy);
    expect(
      tester.getTopLeft(tiles.first).dx,
      lessThan(tester.getTopLeft(tiles.last).dx),
    );
  });

  testWidgets(
    'profile prioritizes language rows and compact connection actions',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var followers = 0, following = 0, returned = 0, previews = 0;
      final member = const MemberProfile(
        'me',
        'Salma',
        'salma',
        'ar',
        ['en', 'fr'],
        'A longer biography that must come after the languages.',
        null,
        socialStats: MemberSocialStats(followerCount: 12, followingCount: 24),
      );
      Widget app(Locale locale, double scale) => ProviderScope(
        overrides: [
          profileLanguagesProvider('me').overrideWith(
            (ref) async => const LanguageMatrix(
              nativeLanguages: ['ar'],
              learningLanguages: [
                LearningLanguageEntry('en', 'ADVANCED'),
                LearningLanguageEntry('fr', 'BEGINNER'),
              ],
            ),
          ),
        ],
        child: MaterialApp(
          locale: locale,
          theme: SadaTheme.light,
          darkTheme: SadaTheme.dark,
          themeMode: locale.languageCode == 'ar'
              ? ThemeMode.dark
              : ThemeMode.light,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            appBar: AppBar(title: const Text('Profile')),
            body: AccountProfileView(
              member: member,
              hasNewFollowers: true,
              imageOrigin: Uri.https('test.invalid'),
              roomId: 'live-room',
              roomHighlight: ProfileLiveRoomCard(
                title: 'English practice',
                count: 1,
                onReturnToRoom: () => returned++,
              ),
              onUploadAvatar: (_, _) async {},
              onEditProfile: () {},
              onPreviewProfile: () => previews++,
              onOpenFollowers: () => followers++,
              onOpenFollowing: () => following++,
              onOpenAchievements: () {},
              onSignOut: () {},
            ),
          ),
        ),
      );
      await tester.pumpWidget(app(const Locale('en'), 1));
      await tester.pumpAndSettle();
      final left = find.byKey(const ValueKey('profile-followers'));
      final right = find.byKey(const ValueKey('profile-following'));
      expect(
        find.descendant(of: left, matching: find.text('New followers')),
        findsOneWidget,
      );
      expect(tester.getTopLeft(left).dy, tester.getTopLeft(right).dy);
      await tester.tap(left);
      await tester.tap(right);
      expect((followers, following), (1, 1));
      await tester.tap(find.text('Preview profile'));
      expect(previews, 1);
      expect(find.byType(ProfileLanguageTile), findsNWidgets(3));
      expect(find.text('ع'), findsOneWidget);
      final tiles = find.byType(ProfileLanguageTile);
      final lastLanguage = tiles.last;
      expect(
        tester.getTopLeft(tiles.at(1)).dy,
        lessThan(tester.getTopLeft(tiles.at(2)).dy),
      );
      expect(
        tester.getTopLeft(tiles.at(1)).dx,
        tester.getTopLeft(tiles.at(2)).dx,
      );
      final hero = tester.widget<Card>(
        find.byKey(const ValueKey('owner-profile-identity')),
      );
      expect(hero.shape, SadaShapes.expressiveSurface);
      final edit = tester.widget<FilledButton>(
        find.byKey(const ValueKey('owner-profile-edit')),
      );
      expect(edit.style!.sizeVariant, ButtonSizeVariant.medium);
      expect(edit.style!.shapeVariant, ButtonShapeVariant.round);
      expect(
        tester.getSize(find.byKey(const ValueKey('owner-profile-edit'))).height,
        greaterThanOrEqualTo(56),
      );
      final live = find.widgetWithText(FilledButton, 'Return to room');
      await tester.ensureVisible(live);
      await tester.tap(live);
      expect(returned, 1);
      expect(find.text('You’re live'), findsOneWidget);
      final bio = find.text(member.bio);
      await tester.scrollUntilVisible(
        bio,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(lastLanguage).dy,
        lessThan(tester.getTopLeft(bio).dy),
      );
      expect(tester.takeException(), isNull);

      tester.view.physicalSize = const Size(320, 680);
      await tester.pumpWidget(app(const Locale('ar'), 2));
      await tester.pumpAndSettle();
      final list = find.byType(ListView).first;
      await tester.drag(list, const Offset(0, 1000));
      await tester.pumpAndSettle();
      await tester.ensureVisible(right);
      expect(tester.getTopLeft(left).dy, lessThan(tester.getTopLeft(right).dy));
      Finder language(String code) => find.byWidgetPredicate(
        (widget) => widget is ProfileLanguageTile && widget.code == code,
      );
      await tester.scrollUntilVisible(
        language('fr'),
        180,
        scrollable: find
            .descendant(of: list, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(language('en')).dy,
        lessThan(tester.getTopLeft(language('fr')).dy),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
