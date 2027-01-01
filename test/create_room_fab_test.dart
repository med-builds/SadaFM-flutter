import 'package:sadafm_mobile/features/discovery/presentation/screens/live_discovery_screen.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/app.dart';
import 'package:sadafm_mobile/features/discovery/presentation/widgets/room_discovery_card.dart';

import 'support/live_app_fixture.dart';

void main() {
  testWidgets(
    'Rooms list scrolls under the FAB without trapping the final Join',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetViewInsets);

      await tester.pumpWidget(liveAppFixture(tester, roomCount: 12));
      await tester.pumpAndSettle();
      final fab = find.byType(FloatingActionButton);
      final list = find.descendant(
        of: find.byType(LiveDiscoveryScreen),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              axisDirectionToAxis(widget.axisDirection) == Axis.vertical,
        ),
      );
      final bar = find.byType(NavigationBar);
      expect(fab, findsOneWidget);
      expect(find.byTooltip('Create room'), findsOneWidget);
      final position = tester.getRect(fab);
      expect(position.center.dx, greaterThan(195));
      expect(position.bottom, lessThan(tester.getRect(bar).top));
      expect(tester.getRect(list).bottom, tester.getRect(bar).top);
      expect(tester.getRect(list).bottom, greaterThan(position.bottom));

      expect(find.text('Join room').hitTestable(), findsWidgets);

      final finalRoom = find.text('Server room 12');
      await tester.scrollUntilVisible(finalRoom, 300, scrollable: list);
      final scroll = tester.state<ScrollableState>(list).position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.getRect(fab), position);
      final lastJoin = find.descendant(
        of: find.ancestor(
          of: finalRoom,
          matching: find.byType(RoomDiscoveryCard),
        ),
        matching: find.text('Join room'),
      );
      expect(lastJoin.hitTestable(), findsOneWidget);
      expect(tester.getRect(lastJoin).bottom, lessThan(position.top));
      await tester.tap(fab);
      await tester.pumpAndSettle();
      expect(find.text('Open room'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(fab, findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.tap(find.text('People'));
      await tester.pumpAndSettle();
      expect(fab, findsNothing);
      await tester.tap(find.text('Rooms'));
      await tester.pumpAndSettle();
      expect(tester.getRect(fab), position);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(SadaApp)),
      );
      await container
          .read(accountPreferencesProvider.notifier)
          .savePreferences(language: 'ar');
      await tester.pumpAndSettle();
      expect(tester.getRect(fab).center.dx, lessThan(195));
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('FAB morphs on press but not with Reduce Motion', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(
      tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
    );
    await tester.pumpWidget(liveAppFixture(tester, roomCount: 12));
    await tester.pumpAndSettle();
    final fab = find.byType(FloatingActionButton);
    final rect = tester.getRect(fab);
    ShapeBorder? shape(Set<WidgetState> states) =>
        WidgetStateProperty.resolveAs(
          tester.widget<FloatingActionButton>(fab).shape,
          states,
        );

    expect(shape({}), isNot(shape({WidgetState.pressed})));
    final touch = await tester.startGesture(rect.center);
    await tester.pumpAndSettle();
    expect(tester.getRect(fab), rect);
    await touch.cancel();
    await tester.pumpAndSettle();

    tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pumpAndSettle();
    expect(shape({}), shape({WidgetState.pressed}));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
