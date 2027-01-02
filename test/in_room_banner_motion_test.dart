import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/app/live_router.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/live_in_room_banner.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

class _Member extends MemberProfileController {
  @override
  Future<MemberProfile?> build() async =>
      const MemberProfile('me', 'Me', 'me', 'ar', ['en'], '', null);
}

class _Voice extends LiveVoice {
  _Voice(super.api);
  bool microphoneOn = false;

  @override
  bool get connected => true;
  @override
  bool get mayPublish => true;
  @override
  bool get micOn => microphoneOn;

  @override
  Future<void> microphone(bool enable) async {
    microphoneOn = enable;
    notifyListeners();
  }
}

JoinedRoom _joined({String role = 'SPEAKER'}) => JoinedRoom.fromJson({
  'role': role,
  'room': {
    'id': 'room',
    'title': 'French Bistro',
    'targetLanguage': 'fr',
    'participantCount': 1,
    'maxStageSeats': 8,
    'hostId': role == 'HOST' ? 'me' : 'host',
    'host': {'displayName': 'Host'},
  },
  'snapshot': {
    'speakers': [
      {'userId': role == 'HOST' ? 'me' : 'host', 'displayName': 'Host'},
      if (role != 'HOST') {'userId': 'me', 'displayName': 'Me'},
    ],
    'hostMuted': <Object>[],
    'audience': {
      'audiencePreview': <Object>[],
      'hasMoreAudience': false,
      'nextCursor': null,
    },
  },
});

_Voice _voice(WidgetTester tester, {bool inRoom = true}) {
  final client = MockClient((_) async => throw StateError('no requests'));
  addTearDown(client.close);
  final voice = _Voice(
    RoomApi(
      ApiClient(
        origin: Uri.https('rooms.test'),
        client: client,
        accessToken: () async => 'fixture',
      ),
    ),
  )..fresh = true;
  if (inRoom) {
    voice
      ..roomId = 'room'
      ..joined = _joined();
  }
  addTearDown(voice.dispose);
  return voice;
}

Future<void> _pump(
  WidgetTester tester,
  _Voice voice, {
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  if (reduceMotion) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  final router = GoRouter(
    initialLocation: '/rooms',
    routes: [
      ShellRoute(
        builder: (context, state, child) => Scaffold(
          body: Column(
            children: [
              Expanded(child: child),
              LiveInRoomBanner(voice: voice, path: state.uri.path),
            ],
          ),
        ),
        routes: [
          GoRoute(path: '/rooms', builder: (_, _) => const Text('Rooms')),
          GoRoute(
            path: '/room/:id',
            pageBuilder: (c, s) => sadaRoomPage(
              context: c,
              child: const Scaffold(body: Text('Room page')),
            ),
          ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        memberProfileProvider.overrideWith(_Member.new),
        configurationProvider.overrideWithValue(
          const MobileConfiguration(
            '',
            '',
            '',
            'https://users.test',
            'https://rooms.test',
          ),
        ),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: SadaTheme.light,
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
      ),
    ),
  );
}

final _bar = find.byKey(const ValueKey('live-room-return-bar'));
final _keepalive = find.byKey(const ValueKey('mini-room-keepalive'));
final _progress = find.byKey(const ValueKey('mini-room-keepalive-progress'));

/// Bounded settle: the keepalive ticker schedules a frame every second,
/// so pumpAndSettle would never return while a warning is active.
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  await tester.pump();
}

void _startKeepalive(_Voice voice, int seconds) {
  voice
    ..joined = _joined(role: 'HOST')
    ..soloRoomIdleWarning = (targetUserId: 'me', extensionMinutes: 5)
    ..soloRoomIdleWarningExpiresAt = DateTime.now().add(
      Duration(seconds: seconds),
    )
    ..notifyListeners();
}

void main() {
  testWidgets('banner slides in when the session starts, out when it ends', (
    tester,
  ) async {
    final voice = _voice(tester, inRoom: false);
    await _pump(tester, voice);
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);

    voice
      ..roomId = 'room'
      ..joined = _joined()
      ..notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Mid-entrance: present but still fading/sliding, not popped in.
    expect(_bar, findsOneWidget);
    final opacity = tester
        .widgetList<FadeTransition>(
          find.ancestor(of: _bar, matching: find.byType(FadeTransition)),
        )
        .map((w) => w.opacity.value);
    expect(opacity.any((value) => value > 0 && value < 1), isTrue);
    await tester.pumpAndSettle();
    expect(_bar, findsOneWidget);

    voice
      ..roomId = null
      ..joined = null
      ..notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_bar, findsOneWidget); // exiting, not vanished
    await tester.pumpAndSettle();
    expect(_bar, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduce motion: banner and urgent strip cut, no slide', (
    tester,
  ) async {
    final voice = _voice(tester, inRoom: false);
    await _pump(tester, voice, reduceMotion: true);
    await tester.pumpAndSettle();

    voice
      ..roomId = 'room'
      ..joined = _joined()
      ..notifyListeners();
    await tester.pump();
    expect(_bar, findsOneWidget);
    final transforms = tester
        .widgetList<Transform>(
          find.ancestor(of: _bar, matching: find.byType(Transform)),
        )
        .map((w) => w.transform.getTranslation().y);
    expect(transforms.every((y) => y == 0), isTrue);

    _startKeepalive(voice, 45);
    await tester.pump();
    expect(_keepalive, findsOneWidget);
    // Priority swap to mic-denied replaces immediately, no overlap.
    voice
      ..soloRoomIdleWarning = null
      ..soloRoomIdleWarningExpiresAt = null
      ..error = MicrophoneFailure.permissionDenied
      ..notifyListeners();
    await tester.pump();
    expect(_keepalive, findsNothing);
    expect(find.byKey(const ValueKey('mini-room-mic-denied')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('urgent strip swaps on shared axis and grows the banner', (
    tester,
  ) async {
    final voice = _voice(tester);
    await _pump(tester, voice);
    await tester.pumpAndSettle();
    final collapsed = tester.getSize(_bar).height;

    _startKeepalive(voice, 45);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(_keepalive, findsOneWidget);
    await _settle(tester);
    expect(_keepalive, findsOneWidget);
    expect(find.byKey(const ValueKey('mini-room-stay-live')), findsOneWidget);
    expect(collapsed, greaterThan(0));

    // De-escalate: keepalive (rank 0) -> mic denied (rank 1) crossfades
    // with both strips briefly mounted, then only the new one remains.
    voice
      ..soloRoomIdleWarning = null
      ..soloRoomIdleWarningExpiresAt = null
      ..error = MicrophoneFailure.permissionDenied
      ..notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(_keepalive, findsOneWidget);
    expect(find.byKey(const ValueKey('mini-room-mic-denied')), findsOneWidget);
    await tester.pumpAndSettle();
    expect(_keepalive, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('keepalive countdown drains smoothly and turns critical', (
    tester,
  ) async {
    final voice = _voice(tester);
    await _pump(tester, voice);
    await tester.pumpAndSettle();

    _startKeepalive(voice, 60);
    await _settle(tester);
    double value() => tester.widget<LinearProgressIndicator>(_progress).value!;
    expect(value(), closeTo(1, 0.05));

    // Deadline jumps to 30s: the bar tweens toward 0.5 instead of
    // snapping, so mid-animation it sits between the two values.
    voice
      ..soloRoomIdleWarningExpiresAt = DateTime.now().add(
        const Duration(seconds: 30),
      )
      ..notifyListeners();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(value(), inInclusiveRange(0.55, 0.95));
    await _settle(tester);
    expect(value(), closeTo(0.5, 0.05));

    // Final 10s: container shifts amber -> error.
    final scheme = Theme.of(tester.element(_keepalive)).colorScheme;
    Color stripColor() =>
        (tester.widget<AnimatedContainer>(_keepalive).decoration!
                as ShapeDecoration)
            .color!;
    expect(stripColor(), isNot(scheme.errorContainer));
    voice
      ..soloRoomIdleWarningExpiresAt = DateTime.now().add(
        const Duration(seconds: 8),
      )
      ..notifyListeners();
    await _settle(tester);
    expect(stripColor(), scheme.errorContainer);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mic glyph crossfades without moving the target', (tester) async {
    final voice = _voice(tester);
    await _pump(tester, voice);
    await tester.pumpAndSettle();
    final mic = find.byKey(const ValueKey('mini-room-mic'));
    final before = tester.getRect(mic);
    expect(find.byIcon(Icons.mic_off_outlined), findsOneWidget);

    await tester.tap(mic);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    // Both glyphs mounted mid-crossfade; target geometry unchanged.
    expect(find.byIcon(Icons.mic), findsOneWidget);
    expect(find.byIcon(Icons.mic_off_outlined), findsOneWidget);
    expect(tester.getRect(mic), before);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mic), findsOneWidget);
    expect(find.byIcon(Icons.mic_off_outlined), findsNothing);
    expect(find.text('Mic on'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('room route fade-through scales in and reverses on pop', (
    tester,
  ) async {
    final voice = _voice(tester);
    await _pump(tester, voice);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('mini-room-return')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final roomText = find.text('Room page');
    expect(roomText, findsOneWidget);
    final scales = tester
        .widgetList<ScaleTransition>(
          find.ancestor(of: roomText, matching: find.byType(ScaleTransition)),
        )
        .map((w) => w.scale.value);
    expect(scales.any((value) => value > 0.96 && value < 1), isTrue);
    await tester.pumpAndSettle();
    expect(_bar, findsNothing); // banner hidden inside the room

    final context = tester.element(roomText);
    GoRouter.of(context).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(roomText, findsOneWidget); // reversing, not cut
    await tester.pumpAndSettle();
    expect(roomText, findsNothing);
    expect(_bar, findsOneWidget); // minimized banner back
    expect(tester.takeException(), isNull);
  });

  testWidgets('room page is native on Apple, dissolve on reduce motion', (
    tester,
  ) async {
    late Page<void> apple;
    late Page<void> reduced;
    await tester.pumpWidget(
      MaterialApp(
        theme: SadaTheme.build(Brightness.light, platform: TargetPlatform.iOS),
        home: Builder(
          builder: (context) {
            apple = sadaRoomPage(context: context, child: const SizedBox());
            return const SizedBox();
          },
        ),
      ),
    );
    expect(apple, isA<MaterialPage<void>>());

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('reduced-motion-app'),
        theme: SadaTheme.build(
          Brightness.light,
          platform: TargetPlatform.android,
        ),
        home: Builder(
          builder: (context) {
            reduced = sadaRoomPage(context: context, child: const SizedBox());
            return const SizedBox();
          },
        ),
      ),
    );
    expect(reduced, isA<CustomTransitionPage<void>>());
    expect(
      (reduced as CustomTransitionPage<void>).transitionDuration,
      const Duration(milliseconds: 150),
    );
  });
}
