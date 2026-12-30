// Only built on the isolated simulator verification branch; never shipped.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_activity_portrait.dart';

Future<void> main() async {
  if (!kDebugMode ||
      !Platform.isIOS ||
      !const bool.fromEnvironment('SADAFM_NATIVE_ACTIVITY_FIXTURE')) {
    throw StateError('The Live Activity fixture is simulator CI only.');
  }
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MaterialApp(home: _Fixture()));
}

class _Fixture extends StatefulWidget {
  const _Fixture();

  @override
  State<_Fixture> createState() => _FixtureState();
}

class _FixtureState extends State<_Fixture> {
  static const _channel = MethodChannel('sadafm/room_live_activity');
  static const _token = '00000000000000000000000000000001';
  static const _scenarios = [
    ('Listening', RoomLiveActivityPhase.listening, null),
    ('Active speaker', RoomLiveActivityPhase.listening, null),
    ('Micro-Mic', RoomLiveActivityPhase.microMic, null),
    ('Stage invite', RoomLiveActivityPhase.stageInvite, null),
    (
      'Quick quiz',
      RoomLiveActivityPhase.activityResponse,
      RoomLiveActivityKind.quiz,
    ),
    (
      'Word clue',
      RoomLiveActivityPhase.activityResponse,
      RoomLiveActivityKind.wordClue,
    ),
    ('Hot seat', RoomLiveActivityPhase.yourTurn, RoomLiveActivityKind.hotSeat),
    (
      'Two Truths',
      RoomLiveActivityPhase.activityResponse,
      RoomLiveActivityKind.twoTruths,
    ),
    (
      'Story Chain',
      RoomLiveActivityPhase.yourTurn,
      RoomLiveActivityKind.storyChain,
    ),
    ('Poll', RoomLiveActivityPhase.activityResponse, RoomLiveActivityKind.poll),
    ('Reconnecting', RoomLiveActivityPhase.reconnecting, null),
  ];
  late final _started = DateTime.now().millisecondsSinceEpoch;
  String _result = 'Connecting to ActivityKit';
  bool _ready = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    // Render the diagnostic screen first, but expose no synthetic controls
    // until the debug-simulator native probe has verified the launch argument.
    try {
      final native = await _channel
          .invokeMapMethod<String, Object?>('fixtureState')
          .timeout(const Duration(seconds: 10));
      if (native == null || native['count'] != 0) {
        throw StateError('Native startup state is not empty');
      }
      if (!mounted) return;
      setState(() {
        _ready = true;
        _result = 'Ready';
      });
    } catch (error) {
      if (mounted) setState(() => _result = 'Native startup error: $error');
    }
  }

  Future<void> _show(
    (String, RoomLiveActivityPhase, RoomLiveActivityKind?) scenario,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = 'Working';
    });
    try {
      final (label, phase, kind) = scenario;
      final mic = phase == RoomLiveActivityPhase.microMic;
      final timed =
          mic || phase == RoomLiveActivityPhase.stageInvite || kind != null;
      final hasSpeaker = label == 'Active speaker' || mic;
      final portrait = hasSpeaker
          ? await loadRoomActivityPortrait(
              'asset:assets/avatars/${mic ? 'jilali' : 'amina'}.jpg',
              null,
            )
          : null;
      if (hasSpeaker && portrait == null) throw StateError('Missing portrait');
      final now = DateTime.now().millisecondsSinceEpoch;
      await _channel.invokeMethod<void>('sync', {
        'token': _token,
        'startedAt': _started,
        'phase': phase.name,
        'microphoneOn': mic,
        if (timed) 'deadline': now + 38000,
        if (timed && phase != RoomLiveActivityPhase.stageInvite)
          'timerStartedAt': now - 22000,
        'language': 'en',
        'participantCount': 8,
        if (hasSpeaker) 'speakerName': mic ? 'Jilali' : 'Amina',
        if (hasSpeaker) 'speakerPortrait': portrait,
        if (hasSpeaker) 'speakerEnergy': 3,
        if (hasSpeaker) 'speakerExpiresAt': now + 45000,
        if (kind != null) 'activityKind': kind.name,
        if (kind != null) 'actionExpiresAt': now + 45000,
        if (mic) 'stageMic': true,
        'allowRemote': false,
      });
      // Confirm the actual ActivityKit state, not just a successful IPC call.
      final expected = <String, Object?>{
        'count': 1,
        'phase': phase.name,
        'kind': kind?.name ?? '',
        'hasPortrait': hasSpeaker,
        'speaker': hasSpeaker ? (mic ? 'Jilali' : 'Amina') : '',
        'hasDeadline': timed,
        'stageMic': mic,
        'active': true,
      };
      // ActivityKit publishes updated descriptors asynchronously. The CI logs
      // showed the new content arriving after the first immediate read.
      final wait = Stopwatch()..start();
      Map<String, Object?>? native;
      List<String> mismatches;
      do {
        native = await _channel.invokeMapMethod<String, Object?>('fixtureState');
        mismatches = [
          for (final entry in expected.entries)
            if (native?[entry.key] != entry.value)
              '${entry.key}: received ${native?[entry.key]}, expected ${entry.value}',
        ];
        if (mismatches.isEmpty) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      } while (wait.elapsed < const Duration(seconds: 5));
      _result = mismatches.isEmpty
          ? 'Native ready: $label'
          : 'Native mismatch: $label (${mismatches.join('; ')})';
    } catch (error) {
      _result = 'Fixture error: $error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _end() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _result = 'Ending native activity';
    });
    try {
      await _channel.invokeMethod<void>('end').timeout(const Duration(seconds: 10));
      final wait = Stopwatch()..start();
      Map<String, Object?>? state;
      do {
        state = await _channel.invokeMapMethod<String, Object?>('fixtureState');
        if (state?['count'] == 0) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      } while (wait.elapsed < const Duration(seconds: 5));
      _result = state?['count'] == 0 ? 'Native ended' : 'Native still present';
    } catch (error) {
      _result = 'Native dismissal error: $error';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Simulator fixture only')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_result),
          const SizedBox(height: 8),
          if (_ready)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final scenario in _scenarios)
                  FilledButton(
                    onPressed: _busy ? null : () => _show(scenario),
                    child: Text(scenario.$1),
                  ),
                OutlinedButton(
                  onPressed: _busy ? null : _end,
                  child: const Text('End activity'),
                ),
              ],
            ),
        ],
      ),
    ),
  );
}
