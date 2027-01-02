import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/request_feedback.dart';
import 'package:sadafm_mobile/design_system/skeletons.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/design_system/widgets.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return (math.max(first, second) + 0.05) / (math.min(first, second) + 0.05);
}

Widget _app(Widget home, {ThemeData? theme, MediaQueryData? media}) =>
    MaterialApp(
      theme: theme ?? SadaTheme.light,
      themeAnimationDuration: Duration.zero,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: media == null
          ? null
          : (context, child) => MediaQuery(data: media, child: child!),
      home: Scaffold(body: home),
    );

void main() {
  test('outlined, segmented and chip themes draw no outline', () {
    for (final theme in [
      SadaTheme.light,
      SadaTheme.dark,
      SadaTheme.highContrastLight,
      SadaTheme.highContrastDark,
    ]) {
      final scheme = theme.colorScheme;
      final outlined = theme.outlinedButtonTheme.style!;
      expect(outlined.side!.resolve({}), BorderSide.none);
      expect(outlined.side!.resolve({WidgetState.disabled}), BorderSide.none);
      expect(outlined.backgroundColor!.resolve({}), scheme.primaryContainer);
      expect(outlined.foregroundColor!.resolve({}), scheme.onPrimaryContainer);

      final segmented = theme.segmentedButtonTheme.style!;
      expect(segmented.side!.resolve({}), BorderSide.none);
      expect(segmented.side!.resolve({WidgetState.selected}), BorderSide.none);
      expect(
        segmented.backgroundColor!.resolve({WidgetState.selected}),
        scheme.primaryContainer,
      );
      expect(
        segmented.foregroundColor!.resolve({WidgetState.selected}),
        scheme.onPrimaryContainer,
      );
      expect(
        segmented.backgroundColor!.resolve({}),
        scheme.surfaceContainerHigh,
      );

      final chip = theme.chipTheme;
      expect(chip.side, BorderSide.none);
      expect(chip.selectedColor, scheme.primaryContainer);
      expect(chip.backgroundColor, scheme.surfaceContainerHigh);
      expect(
        chip.color!.resolve({WidgetState.selected}),
        scheme.primaryContainer,
      );
      expect(chip.color!.resolve({}), scheme.surfaceContainerHigh);
      expect(chip.checkmarkColor, scheme.onPrimaryContainer);
      // 20dp label line + 28dp vertical padding = 48dp painted chip.
      expect(
        chip.padding,
        const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
      );
    }
  });

  test('selection defaults are Ocean primary container / primary', () {
    for (final theme in [SadaTheme.light, SadaTheme.dark]) {
      final scheme = theme.colorScheme;
      expect(theme.listTileTheme.selectedTileColor, scheme.primaryContainer);
      expect(theme.listTileTheme.selectedColor, scheme.onPrimaryContainer);
      expect(
        theme.checkboxTheme.fillColor!.resolve({WidgetState.selected}),
        scheme.primary,
      );
      expect(theme.checkboxTheme.side, BorderSide.none);
      expect(
        theme.radioTheme.fillColor!.resolve({WidgetState.selected}),
        scheme.primary,
      );
      expect(
        theme.switchTheme.trackColor!.resolve({WidgetState.selected}),
        scheme.primary,
      );
      expect(
        theme.switchTheme.trackOutlineColor!.resolve({}),
        Colors.transparent,
      );
    }
  });

  testWidgets('chips render at least 48dp tall', (tester) async {
    await tester.pumpWidget(
      _app(
        Wrap(
          children: [
            ChoiceChip(
              label: const Text('All rooms'),
              selected: true,
              onSelected: (_) {},
            ),
            FilterChip(
              label: const Text('French'),
              selected: false,
              onSelected: (_) {},
            ),
          ],
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(ChoiceChip)).height,
      greaterThanOrEqualTo(48),
    );
    expect(
      tester.getSize(find.byType(FilterChip)).height,
      greaterThanOrEqualTo(48),
    );
    expect(tester.takeException(), isNull);
  });

  test(
    'elevated-contrast accent tones strengthen, standard tones unchanged',
    () {
      expect(
        SadaAccent.positive.colors(SadaTheme.light.colorScheme).ink,
        const Color(0xff176b43),
      );
      for (final theme in [
        SadaTheme.mediumContrastLight,
        SadaTheme.mediumContrastDark,
        SadaTheme.highContrastLight,
        SadaTheme.highContrastDark,
      ]) {
        final scheme = theme.colorScheme;
        for (final accent in SadaAccent.values) {
          final tone = accent.colors(scheme);
          expect(
            _contrast(tone.ink, scheme.surfaceContainer),
            greaterThanOrEqualTo(7),
            reason: '${accent.name} ink at elevated contrast',
          );
          expect(
            _contrast(tone.onContainer, tone.container),
            greaterThanOrEqualTo(7),
            reason: '${accent.name} container at elevated contrast',
          );
        }
      }
    },
  );

  testWidgets(
    'skeletons announce loading once and stay static reduced-motion',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _app(
            const SadaListSkeleton(rows: 3, semanticsLabel: 'Loading chats'),
          ),
        );
        expect(find.bySemanticsLabel('Loading chats'), findsOneWidget);
        expect(find.byType(SadaRowSkeleton), findsNWidgets(3));

        await tester.pumpWidget(
          _app(
            const SadaCardSkeleton(semanticsLabel: 'Loading rooms'),
            media: const MediaQueryData(disableAnimations: true),
          ),
        );
        expect(find.bySemanticsLabel('Loading rooms'), findsOneWidget);
        expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets('skeletons fit narrow RTL large-text layouts', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      _app(
        const Directionality(
          textDirection: TextDirection.rtl,
          child: SingleChildScrollView(
            child: Column(children: [SadaListSkeleton(), SadaCardSkeleton()]),
          ),
        ),
        media: const MediaQueryData(textScaler: TextScaler.linear(2)),
      ),
    );
    await tester.pump(SadaMotion.standard);
    expect(tester.takeException(), isNull);
  });

  testWidgets('avatar decodes at display size and initials fit large text', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const PersonAvatar(
          'Alex',
          radius: 24,
          imageUrl: 'https://example.com/avatar.png',
        ),
        media: const MediaQueryData(
          devicePixelRatio: 3,
          textScaler: TextScaler.linear(3),
        ),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect(image.image, isA<ResizeImage>());
    expect((image.image as ResizeImage).width, 144);
    expect((image.image as ResizeImage).height, 144);
    expect(tester.getSize(find.byType(PersonAvatar)), const Size.square(48));

    await tester.pumpWidget(
      _app(
        const PersonAvatar('Alex', radius: 20),
        media: const MediaQueryData(textScaler: TextScaler.linear(3)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getSize(find.byType(PersonAvatar)), const Size.square(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('check-entries copy is reserved for forms', (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) {
            captured = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    const failure = ApiFailure(422);
    expect(
      requestMessage(captured, failure, isForm: true),
      'Check your entries and try again.',
    );
    expect(
      requestMessage(captured, failure),
      'Couldn’t complete that request. Try again.',
    );
    expect(
      requestMessage(
        captured,
        failure,
        contextMessage: 'Couldn’t join that room. Try again.',
      ),
      'Couldn’t join that room. Try again.',
    );
    expect(
      requestMessage(
        captured,
        const ApiFailure(500),
        contextMessage: 'Couldn’t load chats. Try again.',
      ),
      'Couldn’t load chats. Try again.',
    );
  });
}
