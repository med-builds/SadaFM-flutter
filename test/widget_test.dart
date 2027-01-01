import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/design_system/theme.dart';

void main() {
  testWidgets('MaterialApp selects the configured high contrast theme', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(highContrast: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.light,
        darkTheme: SadaTheme.dark,
        highContrastTheme: SadaTheme.highContrastLight,
        highContrastDarkTheme: SadaTheme.highContrastDark,
        home: const Scaffold(body: Text('High contrast')),
      ),
    );

    final context = tester.element(find.text('High contrast'));
    expect(
      Theme.of(context).colorScheme.outline,
      SadaTheme.highContrastLight.colorScheme.outline,
    );
  });

  test('Ocean and Coral theme uses designated semantic colors', () {
    expect(SadaTheme.light.colorScheme.primary, const Color(0xff005c66));
    expect(SadaTheme.dark.colorScheme.primary, const Color(0xff9aeaf5));
    expect(
      SadaTheme.light.colorScheme.secondaryContainer,
      const Color(0xffffe1d9),
    );
  });
}
