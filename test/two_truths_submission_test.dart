import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/design_system/theme.dart';
import 'package:sadafm_mobile/features/engagements/data/engagement_api.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_attention.dart';
import 'package:sadafm_mobile/features/engagements/presentation/providers/live_activity_actions.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/live_activity_panel.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/truths_statement_editor.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

Map<String, dynamic> _waiting({
  String id = 'truths',
  String? speaker = 'speaker',
}) => {
  'id': id,
  'type': 'TWO_TRUTHS',
  'authorId': 'host',
  'speakerUserId': speaker,
};

Map<String, dynamic> _snapshot({
  String role = 'SPEAKER',
  bool moderator = false,
  Map<String, dynamic>? activity,
}) => {
  'role': role,
  'isModerator': moderator,
  'room': {
    'id': 'room-1',
    'title': 'English practice',
    'topic': 'Travel',
    'hostId': 'host',
    'targetLanguage': 'en',
    'nativeLanguage': 'ar',
    'maxStageSeats': 8,
    'status': 'ACTIVE',
    'createdAt': '2026-12-20T12:00:00Z',
    'speakers': ['host', 'speaker', 'other'],
    'participantCount': 4,
    'handRaiseCount': 0,
    'host': {'userId': 'host', 'displayName': 'Host'},
  },
  'snapshot': {
    'speakers': [
      {'userId': 'host', 'displayName': 'Host'},
      {'userId': 'speaker', 'displayName': 'Hana'},
      {'userId': 'other', 'displayName': 'Sam'},
    ],
    'moderators': [],
    'hostMuted': [],
    'handRaiseProfiles': [],
    'handRaiseQueue': [],
    'pendingInvites': [],
    'audience': {
      'audiencePreview': [
        {'userId': 'listener', 'displayName': 'Listener'},
      ],
    },
    'chat': {
      'comments': [],
      'topic': null,
      'muted': false,
      'mutedUsers': [],
      'reactions': [],
    },
    'engagement': {'activity': activity ?? _waiting(), 'poll': null},
  },
};

class _ConnectedVoice extends LiveVoice {
  _ConnectedVoice(super.api);
  @override
  bool get connected => true;
  void update(Map<String, dynamic> value) {
    joined = JoinedRoom.fromJson(value);
    fresh = true;
    notifyListeners();
  }
}

class _Service {
  Map<String, dynamic> activity = _waiting();
  String role = 'SPEAKER';
  bool moderator = false;
  bool fail = false;
  bool loseResponse = false;
  final writes = <Map<String, dynamic>>[];
  late final MockClient transport = MockClient((request) async {
    if (request.method == 'GET') {
      expect(
        request.url.path,
        '/api/v1/voice-rooms/room-1/participants/snapshot',
      );
      return http.Response(
        jsonEncode(
          _snapshot(role: role, moderator: moderator, activity: activity),
        ),
        200,
      );
    }
    expect(request.url.path, '/api/v1/voice-rooms/room-1/activity/statements');
    final fields = jsonDecode(request.body) as Map<String, dynamic>;
    writes.add(fields);
    if (fail) return http.Response('', 503);
    activity = {
      ...activity,
      'authorId': 'speaker',
      'statements': fields['statements'],
    };
    if (loseResponse) throw http.ClientException('lost response');
    return http.Response(jsonEncode({'activity': activity}), 200);
  });
  late final api = ApiClient(
    origin: Uri.https('rooms.test'),
    accessToken: () async => 'token',
    client: transport,
  );
  late final voice = _ConnectedVoice(RoomApi(api))
    ..roomId = 'room-1'
    ..fresh = true
    ..joined = JoinedRoom.fromJson(
      _snapshot(role: role, moderator: moderator, activity: activity),
    );
  LiveActivityActions get actions =>
      LiveActivityActions(voice, EngagementApi(api));
}

void main() {
  test('submit eligibility follows missing statements, assigned seat, and moderation', () {
    final assigned = JoinedRoom.fromJson(_snapshot());
    expect(awaitingTruthsStatements(assigned), isTrue);
    expect(canSubmitTruthsStatements(assigned, 'speaker'), isTrue);
    expect(canSubmitTruthsStatements(assigned, 'other'), isFalse);
    expect(
      liveGameAttention(assigned, 'speaker'),
      ActivityAttention.personalTurn,
    );
    expect(liveGameAttention(assigned, 'other'), ActivityAttention.idle);
    expect(canChooseActivityAnswer(assigned, 'other'), isFalse);
    final listener = JoinedRoom.fromJson(_snapshot(role: 'LISTENER'));
    expect(canSubmitTruthsStatements(listener, 'listener'), isFalse);
    final moderator = JoinedRoom.fromJson(
      _snapshot(role: 'LISTENER', moderator: true),
    );
    expect(canSubmitTruthsStatements(moderator, 'listener'), isTrue);
    final unassigned = JoinedRoom.fromJson(
      _snapshot(activity: _waiting(speaker: null)),
    );
    expect(canSubmitTruthsStatements(unassigned, 'other'), isTrue);
    final published = JoinedRoom.fromJson(
      _snapshot(
        activity: {
          ..._waiting(),
          'statements': ['A', 'B', 'C'],
        },
      ),
    );
    expect(canSubmitTruthsStatements(published, 'speaker'), isFalse);
    expect(truthsStatementsReady(published), isTrue);
  });

  test('statement submissions are round-scoped and confirmed without exposing the lie', () async {
    final service = _Service()..loseResponse = true;
    addTearDown(service.transport.close);
    addTearDown(service.voice.dispose);
    final actions = service.actions;
    expect(await actions.reveal('truths'), isFalse);
    expect(
      await actions.submitTruths('old', 'speaker', ['A', 'B', 'C'], 2),
      isFalse,
    );
    expect(
      await actions.submitTruths('truths', 'other', ['A', 'B', 'C'], 2),
      isFalse,
    );
    expect(
      await actions.submitTruths('truths', 'speaker', ['A', '\u2800', 'C'], 2),
      isFalse,
    );
    expect(service.writes, isEmpty);
    expect(
      await actions.submitTruths('truths', 'speaker', [' A ', 'B', 'C'], 2),
      isTrue,
    );
    expect(service.writes.single, {
      'id': 'truths',
      'statements': ['A', 'B', 'C'],
      'oddIndex': 2,
    });
    expect(service.voice.joined!.activity!['oddIndex'], isNull);
    expect(service.voice.error, isNull);
    expect(
      await actions.submitTruths('truths', 'speaker', ['D', 'E', 'F'], 0),
      isFalse,
    );
    expect(service.writes, hasLength(1));
  });

  testWidgets(
    'web-started game shows the correct action and retains the draft through collapse and failure',
    (tester) async {
      final service = _Service()..fail = true;
      addTearDown(service.transport.close);
      addTearDown(service.voice.dispose);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var expanded = false;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: SadaTheme.light,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => ListenableBuilder(
                  listenable: service.voice,
                  builder: (context, _) => SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          if (expanded)
                            TextButton(
                              onPressed: () => setState(() => expanded = false),
                              child: const Text('Collapse'),
                            ),
                          LiveActivityPanel(
                            service.voice,
                            service.voice.joined!,
                            'speaker',
                            inlineQuick: true,
                            onOpenFocus: expanded
                                ? null
                                : () => setState(() => expanded = true),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add statements'), findsOneWidget);
      expect(find.text('Reveal the answer'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('room-activity-strip')));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('truths-statement-0'));
      final publish = find.byKey(const ValueKey('truths-publish'));
      await tester.enterText(field, 'I speak French');
      await tester.enterText(
        find.byKey(const ValueKey('truths-statement-1')),
        'I live in Rabat',
      );
      await tester.enterText(
        find.byKey(const ValueKey('truths-statement-2')),
        'I live on the moon',
      );
      final odd = find.byKey(const ValueKey('truths-odd-index'));
      await tester.ensureVisible(odd);
      await tester.tap(odd);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Statement 3').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collapse'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('room-activity-strip')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextFormField>(field).controller!.text,
        'I speak French',
      );
      expect(tester.widget<DropdownButtonFormField<int>>(odd).initialValue, 2);
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(
        find.text('Couldn’t complete that request. Try again.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextFormField>(field).controller!.text,
        'I speak French',
      );
      expect(service.writes, hasLength(1));
      service.fail = false;
      await tester.ensureVisible(publish);
      await tester.tap(publish);
      await tester.pumpAndSettle();
      expect(find.byType(TruthsStatementEditor), findsNothing);
      expect(find.text('I speak French'), findsOneWidget);
      expect(find.text('Reveal the answer'), findsOneWidget);
      final readOnlyOption = tester.widget<OutlinedButton>(
        find.byKey(const ValueKey('activity-answer-0')),
      );
      expect(readOnlyOption.onPressed, isNull);
      expect(
        readOnlyOption.style!.foregroundColor!.resolve({WidgetState.disabled}),
        SadaTheme.light.colorScheme.onSurfaceVariant,
      );
      expect(service.writes, hasLength(2));
      expect(service.writes[0], service.writes[1]);
      expect(service.voice.truthsDraft, isNull);
      expect(service.voice.joined!.activity!['oddIndex'], isNull);
    },
  );
}
