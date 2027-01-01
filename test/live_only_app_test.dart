import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/features/discovery/presentation/screens/live_discovery_screen.dart';
import 'package:sadafm_mobile/features/people/presentation/screens/member_directory_screen.dart';
import 'package:sadafm_mobile/features/chats/presentation/screens/live_dm_inbox_screen.dart';
import 'package:sadafm_mobile/features/notifications/presentation/screens/live_alerts_screen.dart';
import 'package:sadafm_mobile/features/profile/presentation/screens/account_profile_screen.dart';

import 'support/live_app_fixture.dart';

void main() {
  testWidgets(
    'authenticated app uses only confirmed service rows across all destinations',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(liveAppFixture(tester, roomCount: 1));
      await tester.pumpAndSettle();
      final screens = <Type>[
        LiveDiscoveryScreen,
        MemberDirectoryScreen,
        LiveDmInboxScreen,
        LiveAlertsScreen,
        AccountProfileScreen,
      ];
      expect(find.text('Server room 1'), findsWidgets);
      for (final (i, screen) in screens.indexed) {
        await tester.tap(find.byKey(ValueKey('sada-nav-destination-$i')));
        await tester.pumpAndSettle();
        expect(find.byType(screen), findsOneWidget);
        expect(find.text('Demo mode · no server connection'), findsNothing);
        expect(find.text('English practice'), findsNothing);
        expect(find.text('Chadia'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets('empty service room response never creates a sample room', (
    tester,
  ) async {
    await tester.pumpWidget(liveAppFixture(tester));
    await tester.pumpAndSettle();
    expect(find.byType(LiveDiscoveryScreen), findsOneWidget);
    expect(find.text('Server room 1'), findsNothing);
    expect(find.text('English practice'), findsNothing);
    expect(find.text('Join room'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
