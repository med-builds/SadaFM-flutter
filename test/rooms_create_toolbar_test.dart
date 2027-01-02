import 'package:sadafm_mobile/features/discovery/presentation/screens/live_discovery_screen.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/app.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/room_discovery_card.dart';

import 'support/live_app_fixture.dart';

void main() {
  testWidgets('Rooms Create is a labeled toolbar action, not a FAB', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(liveAppFixture(tester, roomCount: 12));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(SliverAppBar), findsOneWidget);
    expect(find.text('Happening now'), findsWidgets);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Happening now'), findsOneWidget);
    semantics.dispose();
    expect(find.byKey(const ValueKey('rooms-loaded-search')), findsOneWidget);
    final create = find.byKey(const ValueKey('rooms-create-room'));
    final list = find.descendant(
      of: find.byType(LiveDiscoveryScreen),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable &&
            axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
      ),
    );
    final bar = find.byType(NavigationBar);
    expect(create, findsOneWidget);
    expect(find.text('Create room'), findsOneWidget);
    final position = tester.getRect(create);
    expect(position.center.dx, greaterThan(195));
    expect(position.height, greaterThanOrEqualTo(48));
    expect(position.bottom, lessThan(tester.getRect(bar).top));

    // Large title collapses to the pinned inline toolbar on scroll;
    // Create stays reachable and the final Join is not trapped.
    final finalRoom = find.text('Server room 12');
    await tester.scrollUntilVisible(finalRoom, 300, scrollable: list);
    final scroll = tester.state<ScrollableState>(list).position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Happening now'), findsWidgets);
    expect(tester.getRect(create).top, lessThan(80));
    final lastJoin = find.descendant(
      of: find.ancestor(
        of: finalRoom,
        matching: find.byType(RoomDiscoveryCard),
      ),
      matching: find.text('Join'),
    );
    expect(lastJoin.hitTestable(), findsOneWidget);
    expect(tester.getRect(lastJoin).bottom, lessThan(tester.getRect(bar).top));
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Open room'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Toolbar action remains available with the keyboard inset; only
    // other tabs lose the Rooms-local action.
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    expect(create, findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    expect(create, findsNothing);
    await tester.tap(find.text('Rooms'));
    await tester.pumpAndSettle();
    expect(create, findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SadaApp)),
    );
    await container
        .read(accountPreferencesProvider.notifier)
        .savePreferences(language: 'ar');
    await tester.pumpAndSettle();
    expect(tester.getRect(create).center.dx, lessThan(195));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Rooms Create is icon-only with semantics at enlarged text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    await tester.pumpWidget(liveAppFixture(tester, roomCount: 2));
    await tester.pumpAndSettle();
    final create = find.byKey(const ValueKey('rooms-create-room'));
    expect(create, findsOneWidget);
    expect(find.text('Create room'), findsNothing);
    expect(find.byTooltip('Create room'), findsOneWidget);
    expect(tester.getSize(create).height, greaterThanOrEqualTo(48));
    expect(tester.getSize(create).width, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
