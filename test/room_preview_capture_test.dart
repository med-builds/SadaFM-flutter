import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_session_provider.dart';
import 'package:sadafm_mobile/features/engagements/models/activity.dart';

import 'demo_room_scenarios_test.dart' show openPreviewRoom;

// Capture the real Flutter preview route, not a recreation of its interface.
// Opt in so the normal regression suite does not create image artifacts.
const captureEnabled = bool.fromEnvironment('SADA_ROOM_SCREENSHOTS');
final outputDirectory = Directory('build/room-screenshots');

Future<void> loadCaptureFonts() async {
  // Flutter widget tests otherwise use Ahem. Use the runner's freely
  // distributable font for text in the screenshot fixtures only. It is not
  // bundled in the app and is not a substitute for real-device typography.
  final font = File(
    Platform.environment['SADA_CAPTURE_FONT'] ??
        '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  );
  final data = ByteData.sublistView(await font.readAsBytes());
  // Widget test engines do not automatically register the bundled Material
  // glyph font; use the exact app asset, not substitute squares.
  final materialIcons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await materialIcons.load();
  final emoji = File('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf');
  if (await emoji.exists()) {
    final emojiData = ByteData.sublistView(await emoji.readAsBytes());
    for (final family in ['Noto Color Emoji', 'Apple Color Emoji']) {
      final loader = FontLoader(family)..addFont(Future.value(emojiData));
      await loader.load();
    }
  }
  for (final family in [
    'Roboto',
    '.SF UI Text',
    '.SF UI Display',
    '.SF Pro Text',
    '.SF Pro Display',
    'CupertinoSystemText',
    'CupertinoSystemDisplay',
  ]) {
    final loader = FontLoader(family)..addFont(Future.value(data));
    await loader.load();
  }
}

Future<void> captureRoom(
  WidgetTester tester,
  GlobalKey key,
  String filename,
) async {
  // Allow asset images to decode, then commit the final painted frame.
  await tester.runAsync(() async {
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  final result = await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw StateError('No PNG produced for $filename');
      return await File('${outputDirectory.path}/$filename.png').writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
  expect(result, isNotNull);
  expect(result!.lengthSync(), greaterThan(0));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (!captureEnabled) return;
    await loadCaptureFonts();
    await outputDirectory.create(recursive: true);
    await File('${outputDirectory.path}/README.txt').writeAsString(
      'SadaFM offline Flutter widget-rendered room fixtures.\n'
      'Not authenticated rooms, device captures, or audio verification.\n'
      'Android/iOS control variants use Linux substitute fonts; emoji may differ.\n'
      'Files are rendered at 2x their named logical size. No OS chrome is shown.\n'
      'The keyboard fixture reserves simulated IME space rather than drawing a keyboard.\n',
    );
  });

  for (final (name, roomId, size, platform, expandActivity, keyboard, rtl) in [
    (
      'android-320-stage-8',
      'english',
      const Size(320, 568),
      TargetPlatform.android,
      false,
      false,
      false,
    ),
    (
      'android-390-stage-10-quiz',
      'long-title',
      const Size(390, 844),
      TargetPlatform.android,
      true,
      false,
      false,
    ),
    (
      'android-390-stage-12-poll',
      'full-stage',
      const Size(390, 844),
      TargetPlatform.android,
      true,
      false,
      false,
    ),
    (
      'ios-390-comments-keyboard',
      'english',
      const Size(390, 844),
      TargetPlatform.iOS,
      false,
      true,
      false,
    ),
    (
      'ios-390-micro-mic-invite',
      'micro-mic',
      const Size(390, 844),
      TargetPlatform.iOS,
      false,
      false,
      false,
    ),
    (
      'android-840-activity-and-conversation',
      'full-stage',
      const Size(840, 800),
      TargetPlatform.android,
      true,
      false,
      false,
    ),
    (
      'android-390-rtl-large-high-contrast',
      'arabic-topic',
      const Size(390, 844),
      TargetPlatform.android,
      false,
      false,
      true,
    ),
  ]) {
    testWidgets(
      'capture $name',
      (tester) async {
        final key = GlobalKey();
        if (rtl) {
          tester.platformDispatcher.textScaleFactorTestValue = 1.5;
          tester.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(
                highContrast: true,
                disableAnimations: true,
              );
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          addTearDown(
            tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
          );
        }
        final container = await openPreviewRoom(
          tester,
          roomId,
          size: size,
          captureKey: key,
          locale: rtl ? const Locale('ar') : const Locale('en'),
          themeMode: rtl ? ThemeMode.dark : ThemeMode.light,
        );
        final session = container.read(roomSessionProvider);
        expect(session.room?.id, roomId);

        if (expandActivity) {
          final peek = find.byKey(const ValueKey('demo-room-activity-peek'));
          expect(peek.hitTestable(), findsOneWidget);
          await tester.tap(peek);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ValueKey(('embedded-room-game', roomId))),
            findsOneWidget,
          );
        }
        if (keyboard) {
          final composer = find.byKey(ValueKey('preview-room-comment-$roomId'));
          await tester.enterText(composer, 'I agree with you.');
          tester.view.viewInsets = const FakeViewPadding(bottom: 300);
          await tester.pumpAndSettle();
          expect(session.room?.id, roomId);
          expect(
            container.read(roomSessionProvider).draft,
            'I agree with you.',
          );
        }
        await captureRoom(tester, key, name);
        if (roomId == 'full-stage' && expandActivity && size.width == 390) {
          final switcher = find.byKey(
            const ValueKey('demo-room-switch-activity'),
          );
          await tester.tap(switcher);
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('activity-answer-0')),
            findsOneWidget,
          );
          await captureRoom(tester, key, 'android-390-stage-12-switch-to-quiz');
          final composer = find.byKey(ValueKey('preview-room-comment-$roomId'));
          await tester.enterText(composer, 'My conversation draft');
          tester.view.viewInsets = const FakeViewPadding(bottom: 280);
          await tester.pumpAndSettle();
          expect(
            container.read(roomSessionProvider).draft,
            'My conversation draft',
          );
          await captureRoom(tester, key, 'android-390-activity-with-keyboard');
          FocusManager.instance.primaryFocus?.unfocus();
          tester.view.viewInsets = const FakeViewPadding();
          await tester.pumpAndSettle();
          final answer = find.byKey(const ValueKey('activity-answer-0'));
          await tester.ensureVisible(answer);
          await tester.tap(answer);
          await tester.pumpAndSettle();
          final result = find.byKey(const ValueKey('activity-result-summary'));
          expect(result, findsOneWidget);
          await tester.ensureVisible(result);
          await captureRoom(tester, key, 'android-390-quiz-result');
          expect(
            container.read(roomSessionProvider).draft,
            'My conversation draft',
          );
        }
        if (roomId == 'micro-mic' && !keyboard) {
          container
              .read(roomSessionProvider.notifier)
              .respondToPreviewMicroMic(true);
          await tester.pumpAndSettle();
          expect(container.read(roomSessionProvider).onStage, isTrue);
          expect(container.read(roomSessionProvider).muted, isTrue);
          await captureRoom(tester, key, 'ios-390-micro-mic-accepted-muted');
          await tester.pump(const Duration(seconds: 30));
          expect(container.read(roomSessionProvider).microMicTurnSeconds, 0);
          expect(container.read(roomSessionProvider).onStage, isTrue);
          expect(container.read(roomSessionProvider).muted, isTrue);
          await captureRoom(tester, key, 'ios-390-micro-mic-turn-expired');
        }
      },
      skip: !captureEnabled,
      variant: TargetPlatformVariant.only(platform),
    );
  }
  // Capture every supported engagement through the real host/demo room,
  // using its actual stage, comments, composer and activity components.
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final game in DemoActivity.values) {
      testWidgets(
        'capture ${platform.name} ${game.name} room activity',
        (tester) async {
          final key = GlobalKey();
          final container = await openPreviewRoom(
            tester,
            'host-topic',
            size: const Size(390, 844),
            captureKey: key,
            locale: const Locale('en'),
            themeMode: ThemeMode.light,
          );
          final controller = container.read(roomSessionProvider.notifier);
          controller.preview(game);
          await tester.pumpAndSettle();
          expect(
            container.read(roomSessionProvider).activities,
            contains(game),
          );
          // Capture the actual inline view, not force an unnecessary expanded
          // workspace or keyboard for text activities.
          final peek = find.byKey(const ValueKey('demo-room-activity-peek'));
          expect(peek.hitTestable(), findsOneWidget);
          await captureRoom(tester, key, '${platform.name}-390-${game.name}');
        },
        skip: !captureEnabled,
        variant: TargetPlatformVariant.only(platform),
      );
    }
  }
}
