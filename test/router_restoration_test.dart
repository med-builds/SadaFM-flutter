import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/design_system/platform_navigation.dart';

import 'support/live_app_fixture.dart';

void main() {
  testWidgets('restores the selected tab after the app is recreated', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(liveAppFixture(tester));
    await tester.pumpAndSettle();

    final navigation = find.byType(SadaPlatformNavigation);
    expect(tester.widget<SadaPlatformNavigation>(navigation).selectedIndex, 0);

    await tester.tap(find.byKey(const ValueKey('sada-nav-destination-1')));
    await tester.pumpAndSettle();
    expect(tester.widget<SadaPlatformNavigation>(navigation).selectedIndex, 1);

    await tester.restartAndRestore();
    await tester.pumpAndSettle();

    expect(tester.widget<SadaPlatformNavigation>(navigation).selectedIndex, 1);
  });
}
