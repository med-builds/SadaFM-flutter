import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/context_menu.dart';
import 'package:sadafm_mobile/features/people/models/member_page.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/member_directory_item.dart';
import 'package:sadafm_mobile/features/people/presentation/widgets/people_browse_header.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';
import 'package:sadafm_mobile/l10n/language_labels.dart';

void main() {
  testWidgets('People keeps language context before the primary action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 680);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    var opens = 0;
    var follows = 0;
    var changesAlerts = 0;

    Future<void> show({
      required bool followed,
      bool enlarged = false,
      bool hasKnownChat = false,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: Locale(enlarged ? 'ar' : 'en'),
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(enlarged ? 2 : 1)),
              child: child!,
            ),
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  MemberDirectoryItem(
                    member: MemberSummary.fromJson({
                      'id': 'hana',
                      'displayName': 'Hana',
                      'username': 'hana',
                      'nativeLanguage': 'fr',
                      'learningLanguages': [
                        {'languageCode': 'ar'},
                      ],
                      'followedByMe': followed,
                    }),
                    imageOrigin: Uri.https('test.invalid'),
                    isMatchCard: false,
                    showConnectionActions: true,
                    hasKnownChat: hasKnownChat,
                    showLiveNotifications: followed,
                    isBusy: false,
                    onOpenProfile: () => opens++,
                    onToggleFollow: () => follows++,
                    onOpenLiveNotifications: () => changesAlerts++,
                    onBlock: () {},
                    onJoinRoom: () {},
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(followed: false);
    final follow = find.widgetWithText(FilledButton, 'Follow');
    final title = find.text('Hana');
    final labels = find.textContaining('French', findRichText: true);
    expect(tester.getTopLeft(title).dy, lessThan(tester.getTopLeft(labels).dy));
    expect(
      tester.getTopLeft(labels).dy,
      lessThan(tester.getTopLeft(follow).dy),
    );
    await tester.tap(title);
    await tester.tap(follow);
    expect((opens, follows), (1, 1));
    expect(find.text('Message'), findsNothing);

    // Followed but no conversation known yet: Say hi, not Message. Message
    // is reserved for a known conversation (same rule as the directory).
    await show(followed: true);
    expect(follow, findsNothing);
    expect(find.text('Say hi'), findsOneWidget);
    expect(find.text('Message'), findsNothing);
    expect(find.byTooltip('Live alerts'), findsNothing);
    await show(followed: true, hasKnownChat: true);
    expect(follow, findsNothing);
    expect(find.text('Say hi'), findsNothing);
    expect(find.text('Message'), findsOneWidget);
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    final menu = find.byType(MenuItemButton);
    expect(menu, findsNWidgets(3));
    await tester.tap(find.widgetWithText(MenuItemButton, 'Live alerts'));
    await tester.pumpAndSettle();
    expect(changesAlerts, 1);

    await show(followed: true, enlarged: true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Explore keeps both language roles and only one social action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final semantics = tester.ensureSemantics();
    final member = MemberSummary.fromJson({
      'id': 'hana',
      'displayName': 'Hana',
      'username': 'hana',
      'nativeLanguage': 'fr',
      'learningLanguages': [
        {'languageCode': 'ar'},
      ],
      'followedByMe': false,
    }).withLiveRoom('confirmed-room');
    var followed = 0;
    for (final (locale, theme, scale) in [
      (const Locale('en'), SadaTheme.light, 1.0),
      (const Locale('ar'), SadaTheme.dark, 2.0),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            locale: locale,
            theme: theme,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  MemberDirectoryItem(
                    member: member,
                    imageOrigin: Uri.https('test.invalid'),
                    isMatchCard: false,
                    showLiveNotifications: false,
                    isBusy: false,
                    onOpenProfile: () {},
                    onToggleFollow: () => followed++,
                    onOpenLiveNotifications: () {},
                    onBlock: () {},
                    onJoinRoom: () => fail('Discovery joins from the profile'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(MemberDirectoryItem));
      final labels = AppLocalizations.of(context)!;
      expect(
        find.text(labels.peopleSpeaksLabel(languageLabel(context, 'fr'))),
        findsOneWidget,
      );
      expect(
        find.text(labels.peopleLearningLabel(languageLabel(context, 'ar'))),
        findsOneWidget,
      );
      expect(find.byType(SadaContextMenu), findsNothing);
      expect(find.text(labels.partnerMatchDetails), findsNothing);
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(find.text(labels.peopleQuickHi), findsOneWidget);
      expect(find.text(labels.follow), findsNothing);
      expect(find.text(labels.live), findsOneWidget);
      expect(find.text(labels.joinLiveRoom), findsNothing);
      expect(tester.takeException(), isNull);
    }
    semantics.dispose();
    expect(followed, 0);
  });

  testWidgets(
    'wide RTL header mirrors its selection and honors Reduce Motion',
    (tester) async {
      tester.view.physicalSize = const Size(840, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final semantics = tester.ensureSemantics();
      var view = 'for-you';
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          theme: SadaTheme.highContrastDark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) => PeopleBrowseHeader(
                view: view,
                searchController: controller,
                spokenOptions: const [],
                learningOptions: const [],
                spokenLanguage: null,
                learningLanguage: null,
                onSearch: (_) {},
                onClearSearch: controller.clear,
                onSelectView: (value) => setState(() => view = value),
                onOpenFilters: () {},
                onSelectSpokenLanguage: (_) {},
                onRemoveSpokenFilter: () {},
                onRemoveLearningFilter: () {},
              ),
            ),
          ),
        ),
      );
      final forYou = find.byKey(const ValueKey('people-mode-0'));
      final explore = find.byKey(const ValueKey('people-mode-1'));
      final mode = find.byType(SegmentedButton<String>);
      expect(
        tester.getCenter(forYou).dx,
        greaterThan(tester.getCenter(explore).dx),
      );
      expect(tester.getCenter(forYou).dy, tester.getCenter(explore).dy);
      expect(tester.widget<SegmentedButton<String>>(mode).selected, {
        'for-you',
      });
      expect(
        tester.widget<SegmentedButton<String>>(mode).style?.animationDuration,
        Duration.zero,
      );
      await tester.tap(explore);
      await tester.pumpAndSettle();
      expect(view, 'explore');
      expect(tester.widget<SegmentedButton<String>>(mode).selected, {
        'explore',
      });
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      semantics.dispose();
    },
  );
}
