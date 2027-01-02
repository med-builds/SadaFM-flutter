import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/auth/data/native_auth.dart';
import 'package:sadafm_mobile/features/profile/models/member_profile.dart';
import 'package:sadafm_mobile/features/profile/presentation/providers/member_profile_provider.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/live_voice_provider.dart';
import 'package:sadafm_mobile/features/rooms/presentation/screens/live_room_screen.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/live_room_main_content.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/stage_people.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_participation_button.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/stage_speakers.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/live_activity_panel.dart';
import 'package:sadafm_mobile/features/engagements/presentation/widgets/activity_editor.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_attention.dart';
import 'package:sadafm_mobile/features/engagements/presentation/providers/live_activity_actions.dart';
import 'package:sadafm_mobile/features/engagements/data/engagement_api.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_comments.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/room_comment_gesture.dart';
import 'package:sadafm_mobile/features/rooms/presentation/widgets/live_conversation.dart';
import 'package:sadafm_mobile/l10n/app_localizations.dart';

class _ProfileController extends MemberProfileController {
  @override
  Future<MemberProfile?> build() async =>
      const MemberProfile('host', 'Host', 'host', 'en', [], '', null);
}

class _ConnectedVoice extends LiveVoice {
  _ConnectedVoice(super.api);

  bool simulatedOpenMic = false;
  @override
  bool get micOn => simulatedOpenMic || super.micOn;

  bool online = true;
  @override
  bool get connected => online;

  bool retrying = false;
  @override
  bool get reconnecting => retrying;

  void setReconnecting(bool value) {
    retrying = value;
    fresh = online && !value;
    notifyListeners();
  }

  void setOnline(bool value) {
    online = value;
    fresh = value;
    notifyListeners();
  }

  void updateRoom(Map<String, dynamic> data) {
    joined = JoinedRoom.fromJson(data);
    notifyListeners();
  }

  void publishReaction() {
    reactionBursts = [const RoomReactionBurst(1, 'other', 'CLAP', '👏')];
    notifyListeners();
  }

  void endRoom() {
    unavailableRoom = (roomId: roomId!, ended: true);
    roomId = null;
    joined = null;
    notifyListeners();
  }
}

class _RecoveryVoice extends _ConnectedVoice {
  _RecoveryVoice(super.api);

  bool snapshotRefreshing = false;
  int refreshRequests = 0;
  @override
  bool get refreshing => snapshotRefreshing;

  @override
  Future<void> refresh() async {
    refreshRequests++;
    snapshotRefreshing = true;
    notifyListeners();
  }
}

Map<String, dynamic> _roomJson() => {
  'id': 'room',
  'title': 'Practice',
  'topic': '',
  'hostId': 'host',
  'targetLanguage': 'fr',
  'maxStageSeats': 4,
  'participantCount': 1,
  'host': {'userId': 'host', 'displayName': 'Host'},
};

Map<String, dynamic> _joinedRoomJson({
  String role = 'HOST',
  bool isModerator = false,
  List<Map<String, dynamic>> comments = const [],
  Map<String, dynamic>? activity,
}) => {
  'role': role,
  'isModerator': isModerator,
  'room': _roomJson(),
  'snapshot': {
    'speakers': [
      {'userId': 'host', 'displayName': 'Host', 'avatarUrl': null},
    ],
    'audienceCount': 0,
    'audience': {
      'audiencePreview': [],
      'hasMoreAudience': false,
      'nextCursor': null,
    },
    'moderators': [],
    'hostMuted': [],
    'handRaiseProfiles': [],
    'handRaiseQueue': [],
    'pendingInvites': [],
    'chat': {
      'comments': comments,
      'topic': null,
      'muted': false,
      'mutedUsers': [],
      'reactions': [],
    },
    'engagement': <String, dynamic>{'activity': activity},
  },
};

Map<String, dynamic> _commentJson(int index) => {
  'id': 'comment-$index',
  'authorId': 'listener-$index',
  'type': 'TEXT',
  'content': 'Comment $index',
  'pinnedAt': null,
};

Widget _roomApp({
  required ApiClient api,
  required LiveVoice voice,
  Locale locale = const Locale('en'),
  double textScale = 1,
  bool openActivity = false,
  bool openPoll = false,
}) => ProviderScope(
  overrides: [
    roomClientProvider.overrideWithValue(api),
    liveVoiceProvider.overrideWithValue(voice),
    memberProfileProvider.overrideWith(_ProfileController.new),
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
  child: MaterialApp(
    locale: locale,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    builder: textScale == 1
        ? null
        : (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
    home: LiveRoomScreen(
      'room',
      openActivity: openActivity,
      openPoll: openPoll,
    ),
  ),
);

void main() {
  test('activity attention only promotes a newly useful alternate', () {
    bool promotes(
      ActivityAttention current,
      ActivityAttention alternate,
      ActivityAttention previous,
    ) => shouldPromoteActivity(
      current: current,
      alternate: alternate,
      previousAlternate: previous,
    );
    const idle = ActivityAttention.idle;
    const respond = ActivityAttention.respond;
    const personal = ActivityAttention.personalTurn;
    expect(promotes(idle, respond, idle), isTrue);
    expect(promotes(idle, respond, respond), isFalse);
    expect(promotes(respond, personal, idle), isTrue);
    expect(promotes(respond, respond, idle), isFalse);
    expect(promotes(personal, respond, idle), isFalse);
  });

  test('activity attention follows a confirmed response and role', () {
    JoinedRoom room({
      required Map<String, dynamic> activity,
      String role = 'LISTENER',
      int? guess,
      String? vote,
      bool moderator = false,
      bool chatMuted = false,
    }) {
      final json = _joinedRoomJson(
        role: role,
        activity: activity,
        isModerator: moderator,
      );
      final engagement = json['snapshot']['engagement'] as Map;
      engagement['myGuess'] = guess;
      engagement['myPollVote'] = vote;
      engagement['poll'] = {'id': 'poll', 'status': 'OPEN'};
      json['snapshot']['chat']['muted'] = chatMuted;
      return JoinedRoom.fromJson(json);
    }

    final quiz = {
      'id': 'quiz',
      'type': 'QUIZ_ROUND',
      'options': ['A', 'B'],
    };
    expect(
      liveGameAttention(room(activity: quiz), 'host'),
      ActivityAttention.respond,
    );
    expect(
      liveGameAttention(room(activity: quiz, guess: 0), 'host'),
      ActivityAttention.idle,
    );
    expect(
      liveGameAttention(room(activity: {...quiz, 'answerIndex': 0}), 'host'),
      ActivityAttention.idle,
    );
    final unknownFlag = room(activity: {...quiz, 'flagAssetId': 'flag-999'});
    expect(canChooseActivityAnswer(unknownFlag, 'host'), isFalse);
    expect(liveGameAttention(unknownFlag, 'host'), ActivityAttention.idle);
    final knownFlag = room(activity: {...quiz, 'flagAssetId': 'flag-001'});
    expect(canChooseActivityAnswer(knownFlag, 'host'), isTrue);
    expect(liveGameAttention(knownFlag, 'host'), ActivityAttention.respond);
    expect(
      livePollAttention(room(activity: quiz, guess: 0)),
      ActivityAttention.respond,
    );
    expect(
      livePollAttention(room(activity: quiz, vote: 'A')),
      ActivityAttention.idle,
    );
    final story = {
      'id': 'story',
      'type': 'FINISH_SENTENCE',
      'speakerUserId': 'host',
    };
    expect(
      liveGameAttention(room(activity: story, role: 'SPEAKER'), 'host'),
      ActivityAttention.personalTurn,
    );
    expect(
      liveGameAttention(room(activity: story), 'host'),
      ActivityAttention.idle,
    );
    expect(
      liveGameAttention(
        room(activity: story, role: 'SPEAKER', chatMuted: true),
        'host',
      ),
      ActivityAttention.idle,
    );
    expect(
      liveGameAttention(
        room(activity: {...story, 'status': 'COMPLETED'}, role: 'HOST'),
        'host',
      ),
      ActivityAttention.idle,
    );
    final hot = {'id': 'hot', 'type': 'HOT_SEAT', 'speakerUserId': 'host'};
    expect(
      liveGameAttention(room(activity: hot, role: 'SPEAKER'), 'host'),
      ActivityAttention.personalTurn,
    );
    expect(
      liveGameAttention(room(activity: hot), 'host'),
      ActivityAttention.idle,
    );
    final word = {'id': 'word', 'type': 'WORD_CHALLENGE', 'authorId': 'other'};
    expect(
      liveGameAttention(room(activity: word), 'host'),
      ActivityAttention.respond,
    );
    expect(
      liveGameAttention(
        room(
          activity: {
            ...word,
            'wordGuesses': [
              {'userId': 'host', 'result': 'solved'},
            ],
          },
        ),
        'host',
      ),
      ActivityAttention.idle,
    );
    final truths = {
      'id': 'truths',
      'type': 'TWO_TRUTHS',
      'authorId': 'host',
      'statements': ['A', 'B', 'C'],
    };
    expect(
      liveGameAttention(room(activity: truths, role: 'HOST'), 'host'),
      ActivityAttention.facilitate,
    );
    expect(
      liveGameAttention(room(activity: truths), 'other'),
      ActivityAttention.respond,
    );
    expect(canChooseActivityAnswer(room(activity: truths), 'host'), isFalse);
    expect(
      liveGameAttention(
        room(activity: truths, moderator: true, guess: 1),
        'other',
      ),
      ActivityAttention.facilitate,
    );

    expect(
      liveGameAttention(
        room(activity: {...story, 'storyLineSubmitted': true}, moderator: true),
        'host',
      ),
      ActivityAttention.facilitate,
    );
  });

  testWidgets(
    'same activity identity exposes a new personal turn after typing',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Map<String, dynamic> snapshot({required String speaker}) {
        final data = _joinedRoomJson(
          role: 'SPEAKER',
          activity: {
            'id': 'story-1',
            'type': 'FINISH_SENTENCE',
            'speakerUserId': speaker,
            'turn': speaker == 'host' ? 2 : 1,
            'prompt': 'Then...',
          },
        );
        data['snapshot']['engagement']['poll'] = {
          'id': 'poll-1',
          'status': 'OPEN',
          'question': 'Which topic next?',
          'optionA': 'Travel',
          'optionB': 'Music',
          'countA': 0,
          'countB': 0,
        };
        return data;
      }

      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient(
          (_) async => http.Response(jsonEncode(_roomJson()), 200),
        ),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot(speaker: 'other'));
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      // Peek defaults to the game when both exist; the poll is one
      // explicit switch away, never an auto-swap.
      expect(find.byKey(const ValueKey('room-activity-strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('room-poll-strip')), findsNothing);
      expect(
        find.byKey(const ValueKey('room-switch-activity')).hitTestable(),
        findsOneWidget,
      );
      final composer = find.byKey(const ValueKey('room-comment-composer-room'));
      await tester.enterText(composer, 'Keep my conversation draft');
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      voice.updateRoom(snapshot(speaker: 'host'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('live-room-activity-composer')),
        findsNothing,
      );
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Keep my conversation draft',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      // A new personal turn does not auto-swap the peek either.
      expect(find.byKey(const ValueKey('room-activity-strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('room-poll-strip')), findsNothing);
      expect(voice.draft, 'Keep my conversation draft');
      // Only the switch action changes what the peek shows.
      await tester.tap(find.byKey(const ValueKey('room-switch-activity')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-poll-strip')), findsOneWidget);
      expect(find.byKey(const ValueKey('room-activity-strip')), findsNothing);
      expect(voice.draft, 'Keep my conversation draft');
      expect(voice.roomId, 'room');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('muted participant never gets an unusable word-clue editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic> snapshot(bool muted) {
      final data = _joinedRoomJson(
        role: 'LISTENER',
        activity: {
          'id': 'word-1',
          'type': 'WORD_CHALLENGE',
          'authorId': 'other',
          'prompt': 'A common greeting',
          'wordMask': '_ _ _ _ _',
        },
      );
      data['snapshot']['chat']['muted'] = muted;
      return data;
    }

    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(snapshot(true));
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-activity-strip')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('room-expanded-activity')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('live-activity-draft')), findsNothing);
    expect(
      find.byKey(const ValueKey('live-room-activity-composer')),
      findsNothing,
    );
    voice.updateRoom(snapshot(false));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('live-activity-draft')), findsNothing);
    final expanded = find.byKey(const ValueKey('room-expanded-activity'));
    expect(expanded, findsOneWidget);
    final guess = find.descendant(
      of: expanded,
      matching: find.text('Your guess'),
    );
    expect(guess, findsOneWidget);
    await tester.ensureVisible(guess);
    await tester.tap(guess);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-room-activity-composer')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a personal story turn does not displace an expanded poll', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic> snapshot({bool story = false}) {
      final data = _joinedRoomJson(
        activity: story
            ? {
                'id': 'story-1',
                'type': 'FINISH_SENTENCE',
                'speakerUserId': 'host',
                'turn': 1,
                'prompt': 'Then...',
              }
            : null,
      );
      data['snapshot']['engagement']['poll'] = {
        'id': 'poll-1',
        'status': 'OPEN',
        'question': 'Which topic next?',
        'optionA': 'Travel',
        'optionB': 'Music',
        'countA': 0,
        'countB': 0,
      };
      return data;
    }

    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(snapshot());
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-poll-strip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-expanded-poll')), findsOneWidget);
    voice.updateRoom(snapshot(story: true));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-expanded-poll')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('live-room-activity-composer')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('room-switch-activity')).hitTestable(),
      findsOneWidget,
    );
    expect(voice.roomId, 'room');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'last activity ends without trapping focus or losing chat draft',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient(
          (_) async => http.Response(jsonEncode(_roomJson()), 200),
        ),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      Map<String, dynamic> snapshot(String? activityId) => _joinedRoomJson(
        comments: [_commentJson(0)],
        activity: activityId == null
            ? null
            : {
                'id': activityId,
                'type': 'HOT_SEAT',
                'speakerUserId': 'host',
                'prompt': 'Introduce yourself',
              },
      );
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot('activity-1'));
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      final composer = find.byKey(const ValueKey('room-comment-composer-room'));
      await tester.enterText(composer, 'Keep this room draft');
      final editor = tester.widget<TextField>(composer).controller;
      await tester.tap(find.byKey(const ValueKey('room-activity-strip')));
      await tester.pumpAndSettle();
      final focused = find.byKey(const ValueKey('live-room-activity-focus'));
      expect(focused, findsOneWidget);
      voice.updateRoom(snapshot(null));
      await tester.pumpAndSettle();
      expect(focused, findsNothing);
      expect(
        find.byKey(const ValueKey('live-room-stacked-content')),
        findsOneWidget,
      );
      voice.updateRoom(snapshot('activity-2'));
      await tester.pumpAndSettle();
      expect(focused, findsNothing);
      expect(find.byKey(const ValueKey('room-activity-strip')), findsOneWidget);
      expect(tester.widget<TextField>(composer).controller, same(editor));
      expect(voice.draft, 'Keep this room draft');
      expect(voice.roomId, 'room');
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'regular stage acceptance is room-bound and never opens the mic',
    () async {
      final requests = <http.Request>[];
      final invited = _joinedRoomJson(role: 'LISTENER');
      (invited['snapshot'] as Map<String, dynamic>)['pendingInvites'] = [
        'guest',
      ];
      var accepted = false;
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'POST') accepted = true;
          final response = accepted
              ? _joinedRoomJson(role: 'SPEAKER')
              : invited;
          if (accepted) {
            response['snapshot']['speakers'].add({
              'userId': 'guest',
              'displayName': 'Guest',
            });
          }
          return http.Response(jsonEncode(response), 200);
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(invited);
      addTearDown(voice.dispose);

      expect(await voice.acceptStageInvitation('other-room', 'guest'), isFalse);
      voice.simulatedOpenMic = true;
      expect(await voice.acceptStageInvitation('room', 'guest'), isFalse);
      expect(requests, isEmpty);

      voice.simulatedOpenMic = false;
      expect(await voice.acceptStageInvitation('room', 'guest'), isTrue);
      expect(voice.micOn, isFalse);
      expect(
        requests.where((request) => request.method == 'POST').single.url.path,
        endsWith('/stage/invite/accept'),
      );
    },
  );

  for (final accept in [true, false]) {
    test(
      'a replaced stage invitation is never actionable after revalidation ($accept)',
      () async {
        final requests = <http.Request>[];
        final expires = DateTime.now()
            .add(const Duration(seconds: 60))
            .toUtc()
            .toIso8601String();
        Map<String, dynamic> invitation(String id) {
          final data = _joinedRoomJson(role: 'LISTENER');
          data['snapshot']['pendingInvites'] = ['guest'];
          data['snapshot']['pendingInviteDetails'] = [
            {
              'inviteId': id,
              'userId': 'guest',
              'inviterId': 'host',
              'expiresAt': expires,
            },
          ];
          return data;
        }

        final transport = MockClient((request) async {
          requests.add(request);
          return http.Response(jsonEncode(invitation('replacement')), 200);
        });
        addTearDown(transport.close);
        final voice =
            _ConnectedVoice(
                RoomApi(
                  ApiClient(
                    origin: Uri.https('rooms.test'),
                    client: transport,
                    accessToken: () async => 'token',
                  ),
                ),
              )
              ..roomId = 'room'
              ..fresh = true
              ..joined = JoinedRoom.fromJson(invitation('old'));
        addTearDown(voice.dispose);
        final selected = voice.joined!.stageInviteIdentityFor('guest');
        final result = accept
            ? await voice.acceptStageInvitation(
                'room',
                'guest',
                expectedInvite: selected,
              )
            : await voice.declineStageInvitation(
                'room',
                'guest',
                expectedInvite: selected,
              );
        expect(result, isFalse);
        expect(requests.map((r) => r.method), ['GET']);
        expect(
          voice.joined!.stageInviteIdentityFor('guest')?.inviteId,
          'replacement',
        );
        expect(voice.micOn, isFalse);
      },
    );

    test(
      'lost stage response reconciles only the confirmed state ($accept)',
      () async {
        final requests = <http.Request>[];
        var committed = false;
        final expiry = DateTime.now()
            .add(const Duration(seconds: 60))
            .toUtc()
            .toIso8601String();
        Map<String, dynamic> snapshot() {
          final data = _joinedRoomJson(
            role: committed && accept ? 'SPEAKER' : 'LISTENER',
          );
          if (!committed) {
            data['snapshot']['pendingInvites'] = ['guest'];
            data['snapshot']['pendingInviteDetails'] = [
              {
                'inviteId': 'invite',
                'userId': 'guest',
                'inviterId': 'host',
                'expiresAt': expiry,
              },
            ];
          } else if (accept) {
            data['snapshot']['speakers'].add({
              'userId': 'guest',
              'displayName': 'Guest',
            });
          }
          return data;
        }

        final transport = MockClient((request) async {
          requests.add(request);
          if (request.method == 'POST') {
            committed = true;
            return http.Response('', 503);
          }
          return http.Response(jsonEncode(snapshot()), 200);
        });
        addTearDown(transport.close);
        final voice =
            _ConnectedVoice(
                RoomApi(
                  ApiClient(
                    origin: Uri.https('rooms.test'),
                    client: transport,
                    accessToken: () async => 'token',
                  ),
                ),
              )
              ..roomId = 'room'
              ..fresh = true
              ..joined = JoinedRoom.fromJson(snapshot());
        addTearDown(voice.dispose);
        final selected = voice.joined!.stageInviteIdentityFor('guest');
        final result = accept
            ? await voice.acceptStageInvitation(
                'room',
                'guest',
                expectedInvite: selected,
              )
            : await voice.declineStageInvitation(
                'room',
                'guest',
                expectedInvite: selected,
              );
        expect(result, isTrue);
        expect(requests.map((r) => r.method), ['GET', 'POST', 'GET']);
        expect(voice.joined!.invited('guest'), isFalse);
        expect(voice.joined!.role, accept ? 'SPEAKER' : 'LISTENER');
        expect(voice.error, isNull);
        expect(voice.micOn, isFalse);
      },
    );
  }

  for (final capacity in [8, 10, 12]) {
    testWidgets(
      'full $capacity-seat room stays usable on a 320x568 phone with keyboard',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = ApiClient(
          origin: Uri.https('rooms.test'),
          client: MockClient(
            (_) async => http.Response(jsonEncode(_roomJson()), 200),
          ),
          accessToken: () async => 'token',
        );
        addTearDown(api.client.close);
        final data = _joinedRoomJson(
          comments: [_commentJson(1), _commentJson(2)],
          activity: {
            'id': 'quiz',
            'type': 'QUIZ_ROUND',
            'prompt': 'Which expression starts a conversation?',
            'options': ['Break the ice', 'Hit the road', 'Under the weather'],
          },
        );
        final room = data['room'] as Map<String, dynamic>;
        room['maxStageSeats'] = capacity;
        room['participantCount'] = capacity + 1;
        final snapshot = data['snapshot'] as Map<String, dynamic>;
        snapshot['audienceCount'] = 1;
        snapshot['audience'] = {
          'audiencePreview': [
            {'userId': 'listener-a', 'displayName': 'Listener A'},
          ],
          'hasMoreAudience': false,
          'nextCursor': null,
        };
        snapshot['speakers'] = [
          {'userId': 'host', 'displayName': 'Host'},
          for (var index = 2; index <= capacity; index++)
            {'userId': 'speaker-$index', 'displayName': 'Speaker $index'},
        ];
        final voice = _ConnectedVoice(RoomApi(api))
          ..roomId = 'room'
          ..fresh = true
          ..joined = JoinedRoom.fromJson(data);
        addTearDown(voice.dispose);

        await tester.pumpWidget(_roomApp(api: api, voice: voice));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final composer = find.descendant(
          of: find.byType(RoomCommentComposer),
          matching: find.byType(TextField),
        );
        final controller = tester.widget<TextField>(composer).controller;
        await tester.enterText(composer, 'Keep my draft');
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(tester.getRect(composer).bottom, lessThanOrEqualTo(308));
        expect(
          find.byKey(const ValueKey('room-participation')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('room-toolbar-more')));
        await tester.pumpAndSettle();
        final roster = find.text('See all speakers');
        await tester.ensureVisible(roster);
        await tester.tap(roster);
        await tester.pumpAndSettle();
        final fullStage = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byWidgetPredicate(
            (widget) => widget is StageSpeakers && widget.allSpeakers,
          ),
        );
        expect(fullStage, findsOneWidget);
        expect(
          find.descendant(
            of: fullStage,
            matching: find.byKey(ValueKey('room-speaker-speaker-$capacity')),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: fullStage,
            matching: find.text('On stage · $capacity/$capacity'),
          ),
          findsOneWidget,
        );
        Navigator.of(tester.element(find.byType(LiveRoomScreen))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('room-toolbar-more')));
        await tester.pumpAndSettle();
        final audienceAction = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('View all listeners'),
        );
        await tester.ensureVisible(audienceAction);
        await tester.tap(audienceAction);
        await tester.pumpAndSettle();
        expect(find.text('Listener A'), findsOneWidget);
        Navigator.of(tester.element(find.byType(LiveRoomScreen))).pop();
        tester.view.viewInsets = FakeViewPadding.zero;
        await tester.pumpAndSettle();
        expect(tester.widget<TextField>(composer).controller, same(controller));
        expect(voice.draft, 'Keep my draft');
        expect(voice.connected, isTrue);
        expect(voice.roomId, 'room');
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a live reaction does not resize the comments or dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(
        _joinedRoomJson(comments: [_commentJson(0)]),
      );
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    const dockKey = ValueKey('room-composer-dock');
    const feedKey = PageStorageKey('room-comments-room');
    final dock = tester.getRect(find.byKey(dockKey));
    final feed = tester.getRect(find.byKey(feedKey));

    voice.publishReaction();
    await tester.pump();
    final overlay = find.byKey(const ValueKey('room-reaction-overlay'));
    expect(overlay, findsOneWidget);
    expect(overlay.hitTestable(), findsNothing);
    expect(tester.getRect(find.byKey(dockKey)), dock);
    expect(tester.getRect(find.byKey(feedKey)), feed);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(dockKey)), dock);
    expect(tester.getRect(find.byKey(feedKey)), feed);
    expect(tester.takeException(), isNull);
  });

  testWidgets('comment rows retain identity across reaction and mute updates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Map<String, dynamic> snapshot(int count, {bool muted = false}) {
      final data = _joinedRoomJson(
        role: 'LISTENER',
        comments: [_commentJson(0)],
      );
      data['snapshot']['chat']['muted'] = muted;
      data['snapshot']['chat']['reactions'] = [
        {
          'commentId': 'comment-0',
          'counts': {'CLAP': count},
          'mine': null,
        },
      ];
      return data;
    }

    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(snapshot(1));
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    final row = find.byType(RoomCommentGesture);
    final rowState = tester.state(row);
    final reply = tester.widget<RoomCommentGesture>(row).onReplySelected!;
    final reaction = find.descendant(
      of: find.byType(RoomComments),
      matching: find.byKey(const ValueKey('CLAP')),
    );
    expect(reaction, findsOneWidget);
    voice.publishReaction();
    await tester.pumpAndSettle();
    expect(tester.state(row), same(rowState));
    voice.updateRoom(snapshot(3, muted: true));
    await tester.pumpAndSettle();
    expect(tester.state(row), same(rowState));
    expect(reaction, findsOneWidget);
    expect(tester.widget<RoomCommentGesture>(row).onReplySelected, isNull);
    // A callback held by an older render must also recheck current eligibility.
    reply();
    await tester.pumpAndSettle();
    expect(voice.draftReplyTo, isNull);
    voice.updateRoom(snapshot(3));
    await tester.pumpAndSettle();
    expect(tester.widget<RoomCommentGesture>(row).onReplySelected, isNotNull);
    expect(tester.state(row), same(rowState));
    expect(voice.roomId, 'room');
    expect(tester.takeException(), isNull);
  });

  testWidgets('reconnect preserves the composer instance and pending draft', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _RecoveryVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(
        _joinedRoomJson(comments: [_commentJson(0)]),
      );
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();

    final composer = find.descendant(
      of: find.byType(RoomCommentComposer),
      matching: find.byType(TextField),
    );
    await tester.enterText(composer, 'Keep my draft');
    final controller = tester.widget<TextField>(composer).controller;
    final header = find.byType(AppBar);
    final attendance = find.byKey(const ValueKey('room-header-attendance'));
    final status = find.byKey(const ValueKey('room-header-status'));
    final barHeight = tester.getSize(header).height;
    expect(attendance, findsOneWidget);
    voice.setReconnecting(true);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(status).data, 'Reconnecting…');
    expect(attendance, findsNothing);
    expect(tester.getSize(header).height, barHeight);
    expect(find.byKey(const ValueKey('room-recovery-status')), findsNothing);
    voice.setReconnecting(false);
    voice.setOnline(false);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-recovery-status')), findsOneWidget);
    expect(tester.widget<Text>(status).data, 'Audio disconnected');
    expect(attendance, findsNothing);
    expect(find.byType(RoomComments), findsOneWidget);
    expect(tester.widget<TextField>(composer).controller, same(controller));
    expect(controller!.text, 'Keep my draft');
    voice.setOnline(true);
    voice.fresh = false;
    voice.notifyListeners();
    await tester.pumpAndSettle();
    final retry = find.byKey(const ValueKey('room-recovery-status'));
    expect(retry, findsOneWidget);
    expect(tester.widget<TextButton>(retry).onPressed, isNotNull);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(voice.refreshRequests, 1);
    expect(tester.widget<TextButton>(retry).onPressed, isNull);
    voice.snapshotRefreshing = false;
    voice.setOnline(true);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(tester.widget<TextField>(composer).controller, same(controller));
    expect(voice.draft, 'Keep my draft');
    expect(tester.takeException(), isNull);
  });

  testWidgets('back to audience releases only the stage seat', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var seated = true;
    Map<String, dynamic> snapshot() {
      final data = _joinedRoomJson(role: seated ? 'SPEAKER' : 'LISTENER');
      (data['room'] as Map)['hostId'] = 'actual-host';
      if (!seated) {
        (data['snapshot'] as Map)['speakers'] = [
          {'userId': 'actual-host', 'displayName': 'Host'},
        ];
      }
      return data;
    }

    final writes = <String>[];
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient((request) async {
        if (request.method == 'POST') {
          writes.add(request.url.path);
          if (request.url.path.endsWith('/stage/leave')) seated = false;
          return http.Response('', 204);
        }
        if (request.url.path.endsWith('/snapshot')) {
          return http.Response(jsonEncode(snapshot()), 200);
        }
        return http.Response(jsonEncode(_roomJson()), 200);
      }),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(snapshot());
    addTearDown(voice.dispose);

    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    final composer = find.byKey(const ValueKey('room-comment-composer-room'));
    await tester.enterText(composer, 'Keep the live draft');
    await tester.pumpAndSettle();
    final back = find.byTooltip('Back to audience');
    await tester.tap(back);
    await tester.pumpAndSettle();

    expect(writes, hasLength(1));
    expect(writes.single, endsWith('/stage/leave'));
    expect(voice.roomId, 'room');
    expect(voice.connected, isTrue);
    expect(voice.joined?.role, 'LISTENER');
    expect(voice.draft, 'Keep the live draft');
    expect(back, findsNothing);
    final control = tester.widget<RoomParticipationButton>(
      find.byType(RoomParticipationButton),
    );
    expect(control.label, 'Raise hand');
    expect(tester.takeException(), isNull);
  });

  testWidgets('non-hosts see an active game but cannot launch games', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final writes = <String>[];
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient((request) async {
        if (request.method == 'GET' && request.url.path.endsWith('/room')) {
          return http.Response(jsonEncode(_roomJson()), 200);
        }
        if (request.method == 'POST') writes.add(request.url.path);
        return http.Response('', 204);
      }),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(_joinedRoomJson());
    addTearDown(voice.dispose);

    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    final play = find.byKey(const ValueKey('room-play'));
    expect(play.hitTestable(), findsOneWidget);
    await tester.tap(play);
    await tester.pumpAndSettle();
    expect(find.text('Activity studio').hitTestable(), findsOneWidget);
    Navigator.of(tester.element(find.byType(LiveRoomScreen))).pop();
    await tester.pumpAndSettle();
    final actions = LiveActivityActions(voice, EngagementApi(api));
    for (final (role, moderator) in [
      ('SPEAKER', false),
      ('SPEAKER', true),
      ('LISTENER', false),
    ]) {
      voice.updateRoom(_joinedRoomJson(role: role, isModerator: moderator));
      await tester.pumpAndSettle();
      expect(play, findsNothing);
      expect(await actions.start({'type': 'TWO_TRUTHS'}), isFalse);
      expect(await actions.openPoll('Vote?', 'Yes', 'No'), isFalse);
    }
    expect(writes, isEmpty);

    voice.updateRoom(
      _joinedRoomJson(
        role: 'LISTENER',
        activity: {
          'id': 'host-word',
          'type': 'WORD_CHALLENGE',
          'authorId': 'actual-host',
          'prompt': 'Guess the word',
        },
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('room-activity-strip'));
    expect(strip.hitTestable(), findsOneWidget);
    await tester.tap(strip);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('live-room-activity-composer')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('room-expanded-activity')), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('room-return-to-chat-composer')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-expand-activity')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('room-expanded-activity')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'room reply, draft and comment viewport survive keyboard resize',
    (tester) async {
      tester.view.physicalSize = const Size(320, 650);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient(
          (_) async => http.Response(jsonEncode(_roomJson()), 200),
        ),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(
          _joinedRoomJson(comments: List.generate(12, _commentJson)),
        );
      addTearDown(voice.dispose);
      await tester.pumpWidget(
        _roomApp(
          api: api,
          voice: voice,
          locale: const Locale('ar'),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();

      final field = find.byKey(const ValueKey('room-comment-composer-room'));
      final labels = AppLocalizations.of(tester.element(field))!;
      final comment = find.byType(RoomCommentGesture).hitTestable().first;
      expect(tester.getSize(comment).shortestSide, greaterThanOrEqualTo(48));
      await tester.longPress(comment);
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.reply));
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(RoomCommentComposer));
      final focus = tester.widget<TextField>(field).focusNode!;
      expect(focus.hasFocus, isTrue);
      const draft = 'السطر الأول من التعليق\nالسطر الثاني من التعليق';
      await tester.enterText(field, draft);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      final send = find.byKey(const ValueKey('room-send-comment'));
      final feed = find.byKey(const PageStorageKey('room-comments-room'));
      expect(
        find.byKey(const ValueKey('live-room-comments-focus')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('live-room-stacked-content')),
        findsOneWidget,
      );
      expect(tester.getRect(send).bottom, lessThanOrEqualTo(350));
      expect(tester.getSize(feed).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(send).shortestSide, greaterThanOrEqualTo(48));

      await tester.drag(feed, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      expect(voice.draft, draft);

      tester.view.physicalSize = const Size(640, 420);
      tester.view.viewInsets = const FakeViewPadding(bottom: 204);
      await tester.pumpAndSettle();
      expect(tester.state(find.byType(RoomCommentComposer)), same(state));
      expect(tester.getRect(send).bottom, lessThanOrEqualTo(216));
      expect(tester.getSize(feed).height, greaterThanOrEqualTo(48));
      expect(focus.hasFocus, isTrue);
      expect(voice.draftReplyTo, isNotNull);

      // In this short viewport the app bar does not fit, but its connection cue
      // must still announce transitions without replacing the editor.
      expect(find.byType(AppBar), findsNothing);
      final semantics = tester.ensureSemantics();
      final announcement = find.byKey(
        const ValueKey('room-header-connection-announcement'),
      );
      final connected = tester.getSemantics(announcement);
      final semanticsId = connected.id;
      expect(connected.label, labels.connected);
      expect(connected.flagsCollection.isLiveRegion, isTrue);
      voice.setOnline(false);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(announcement).id, semanticsId);
      expect(
        tester.getSemantics(announcement).label,
        labels.roomAudioDisconnected,
      );
      expect(focus.hasFocus, isTrue);
      expect(voice.draft, draft);
      voice.setOnline(true);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(announcement).id, semanticsId);
      expect(tester.getSemantics(announcement).label, labels.connected);
      semantics.dispose();

      final clear = find.byTooltip(labels.clearReply);
      expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(voice.draftReplyTo, isNull);
      expect(voice.draft, draft);
      // The pane gutter is outside the editor and its toolbar, even in RTL.
      await tester.tapAt(Offset(4, tester.getCenter(feed).dy));
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      expect(voice.draft, draft);
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      final hide = find.byKey(const ValueKey('room-hide-keyboard'));
      expect(tester.getSize(hide).shortestSide, greaterThanOrEqualTo(48));
      await tester.tap(hide);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isFalse);
      expect(voice.draft, draft);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'room focus changes presentation without changing the voice session or draft',
    (tester) async {
      tester.view.physicalSize = const Size(411, 914);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final requests = <http.Request>[];
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET' && request.url.path.endsWith('/room')) {
            return http.Response(
              jsonEncode(_roomJson()),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('', 204);
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(
          _joinedRoomJson(
            comments: [
              for (var index = 1; index <= 5; index++) _commentJson(index),
            ],
            activity: {
              'id': 'activity-1',
              'type': 'QUIZ_ROUND',
              'prompt': 'Which expression starts a conversation?',
              'options': ['Break the ice', 'Hit the road', 'Under the weather'],
            },
          ),
        );
      addTearDown(voice.dispose);

      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();

      expect(
        tester
            .widgetList(
              find.byWidgetPredicate(
                (node) =>
                    node is StageSpeakers ||
                    node is LiveActivityPanel ||
                    node is StagePeople,
              ),
            )
            .map((node) => node.runtimeType)
            .toList(),
        [StageSpeakers, LiveActivityPanel],
      );
      final composer = find.descendant(
        of: find.byType(RoomCommentComposer),
        matching: find.byType(TextField),
      );
      final header = find.byType(AppBar);
      final invite = find.byKey(const ValueKey('room-header-invite'));
      final headerMore = find.descendant(
        of: header,
        matching: find.byKey(const ValueKey('room-header-host-menu')),
      );
      expect(invite, findsNothing);
      expect(headerMore, findsOneWidget);
      await tester.tap(headerMore);
      await tester.pumpAndSettle();
      expect(find.text('Invite someone'), findsOneWidget);
      await tester.tapAt(const Offset(2, 300));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: header, matching: find.text('French')),
        findsOneWidget,
      );
      expect(
        tester.getRect(headerMore).size.shortestSide,
        greaterThanOrEqualTo(48),
      );
      expect(find.byKey(const ValueKey('room-send-comment')), findsNothing);
      await tester.enterText(composer, 'Keep this draft');
      expect(voice.draft, 'Keep this draft');
      expect(
        tester.widget<RoomComments>(find.byType(RoomComments)).expanded,
        isTrue,
      );
      expect(
        find.textContaining('Comment 5', findRichText: true),
        findsOneWidget,
      );
      final strip = find.byKey(const ValueKey('room-activity-strip'));
      expect(strip, findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);

      final microphoneWasOn = voice.micOn;
      final requestsBeforeFocusChanges = requests.length;
      await tester.ensureVisible(strip);
      await tester.pumpAndSettle();
      await tester.tap(strip);
      await tester.pumpAndSettle();
      expect(find.byType(SegmentedButton<LiveRoomFocus>), findsNothing);
      expect(
        find.byKey(const ValueKey('live-room-activity-focus')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('room-game-stage-rail')),
        findsOneWidget,
      );
      expect(
        find.textContaining('Comment 5', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Comment 4'), findsNothing);
      expect(
        find.byKey(const ValueKey('room-expanded-activity')),
        findsOneWidget,
      );
      final panelBottom = tester
          .getRect(find.byKey(const ValueKey('room-expanded-activity')))
          .bottom;
      final commentsTop = tester.getRect(find.byType(LiveConversation)).top;
      expect(commentsTop - panelBottom, lessThanOrEqualTo(24));
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Keep this draft',
      );

      final commentsFocus = find.byKey(
        const ValueKey('room-toggle-comments-focus'),
      );
      expect(find.byTooltip('Focus comments'), findsOneWidget);
      await tester.ensureVisible(commentsFocus);
      await tester.tap(commentsFocus);
      await tester.pumpAndSettle();
      expect(
        tester.widget<RoomComments>(find.byType(RoomComments)).expanded,
        isTrue,
      );
      expect(
        find.textContaining('Comment 5', findRichText: true),
        findsOneWidget,
      );
      expect(find.byTooltip('Back to room'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      expect(
        find.byKey(const ValueKey('room-show-full-stage')),
        findsOneWidget,
      );

      await tester.tap(composer);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('live-room-comments-focus')),
        findsOneWidget,
      );
      expect(
        tester.widget<RoomComments>(find.byType(RoomComments)).expanded,
        isTrue,
      );
      expect(
        find.textContaining('Comment 5', findRichText: true),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('room-show-full-stage')), findsNothing);
      expect(invite, findsNothing);
      expect(find.byKey(const ValueKey('room-play')), findsNothing);
      expect(find.byKey(const ValueKey('room-participation')), findsOneWidget);
      final hostMenu = find.descendant(
        of: find.byType(AppBar),
        matching: find.byKey(const ValueKey('room-header-host-menu')),
      );
      expect(hostMenu, findsOneWidget);
      expect(tester.getRect(composer).bottom, lessThanOrEqualTo(614));
      expect(tester.takeException(), isNull);

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-play')), findsOneWidget);
      expect(
        tester.widget<RoomComments>(find.byType(RoomComments)).expanded,
        isTrue,
      );

      await tester.tap(find.byTooltip('Show full stage'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('room-game-stage-rail')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('room-speaker-stage-compact')),
        findsNothing,
      );
      expect(voice.roomId, 'room');
      expect(voice.connected, isTrue);
      expect(voice.micOn, microphoneWasOn);
      expect(voice.draft, 'Keep this draft');
      expect(
        tester.widget<TextField>(composer).controller!.text,
        'Keep this draft',
      );
      expect(requests, hasLength(requestsBeforeFocusChanges));
    },
  );

  testWidgets(
    'an activity keyboard and temporary collapse preserve a word guess',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient(
          (request) async => http.Response(jsonEncode(_roomJson()), 200),
        ),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(
          _joinedRoomJson(
            activity: {
              'id': 'word-1',
              'type': 'WORD_CHALLENGE',
              'authorId': 'other',
              'prompt': 'A fruit that grows in bunches',
              'wordMask': '_ _ _ _ _',
            },
          ),
        );
      addTearDown(voice.dispose);

      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      final composer = find.descendant(
        of: find.byType(RoomCommentComposer),
        matching: find.byType(TextField),
      );
      final strip = find.byKey(const ValueKey('room-activity-strip'));

      // Typing a room comment must neither open nor display the activity panel.
      await tester.enterText(composer, 'Comment draft');
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('room-expanded-activity')),
        findsNothing,
      );
      expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
      expect(voice.draft, 'Comment draft');

      tester.view.viewInsets = FakeViewPadding.zero;
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(strip);
      await tester.tap(strip);
      await tester.pumpAndSettle();

      final wordField = find.byKey(
        const ValueKey('live-room-activity-composer'),
      );
      await tester.enterText(wordField, 'grape');
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(wordField).controller!.text, 'grape');

      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      final back = find.byKey(const ValueKey('room-return-to-chat-composer'));
      await tester.ensureVisible(back);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(wordField, findsNothing);
      await tester.ensureVisible(strip);
      await tester.tap(strip);
      await tester.pumpAndSettle();

      expect(tester.widget<TextField>(wordField).controller!.text, 'grape');
      expect(voice.draft, 'Comment draft');
      expect(voice.joined!.activity!['id'], 'word-1');
      expect(voice.roomId, 'room');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'story turn uses one contextual dock without overwriting or sending the chat draft',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final writes = <Map<String, dynamic>>[];
      var posted = false, fail = true;
      Map<String, dynamic> snapshot() => _joinedRoomJson(
        activity: {
          'id': 'story-1',
          'type': 'FINISH_SENTENCE',
          'authorId': 'other',
          'speakerUserId': 'host',
          'turn': 3,
          'status': 'ACTIVE',
          'prompt': 'Once upon a time',
          'storyLineSubmitted': posted,
        },
      );
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          if (request.method == 'POST') {
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            expect(request.url.path.endsWith('/activity/story-line'), isTrue);
            if (fail) return http.Response('', 503);
            posted = true;
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode(
              request.url.path.endsWith('/snapshot') ? snapshot() : _roomJson(),
            ),
            200,
          );
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot())
        ..draft = 'Unsent chat';
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      final chat = find.byKey(const ValueKey('room-comment-composer-room'));
      expect(find.text('Unsent chat'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('live-room-activity-composer')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('room-activity-strip')));
      await tester.pumpAndSettle();
      final game = find.byKey(const ValueKey('live-room-activity-composer'));
      expect(game, findsOneWidget);
      expect(chat, findsNothing);
      await tester.enterText(game, 'She found a map.');
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      final send = find.byTooltip('Add story line');
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(voice.activityDraft, 'She found a map.');
      expect(voice.draft, 'Unsent chat');
      fail = false;
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(writes, hasLength(2));
      expect(writes.last, {
        'id': 'story-1',
        'expectedTurn': 3,
        'text': 'She found a map.',
      });
      expect(voice.draft, 'Unsent chat');
      expect(game, findsNothing);
      expect(chat, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty chat gently offers story composer once per actual turn', (
    tester,
  ) async {
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    Map<String, dynamic> snapshot(int turn) => _joinedRoomJson(
      activity: {
        'id': 'story-1',
        'type': 'FINISH_SENTENCE',
        'speakerUserId': 'host',
        'turn': turn,
        'prompt': 'Then...',
      },
    );
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(snapshot(1));
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('live-room-activity-composer'));
    expect(input, findsOneWidget);
    expect(tester.widget<TextField>(input).focusNode!.hasFocus, isFalse);
    await tester.enterText(input, 'Old turn draft');
    await tester.tap(
      find.byKey(const ValueKey('room-return-to-chat-composer')),
    );
    await tester.pumpAndSettle();
    voice.updateRoom(snapshot(1));
    await tester.pumpAndSettle();
    expect(input, findsNothing);
    voice.updateRoom(snapshot(2));
    await tester.pumpAndSettle();
    expect(input, findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back collapses activity before navigating away from the room', (
    tester,
  ) async {
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(
        _joinedRoomJson(
          activity: {
            'id': 'hot-1',
            'type': 'HOT_SEAT',
            'speakerUserId': 'host',
            'prompt': 'Introduce yourself',
          },
        ),
      );
    addTearDown(voice.dispose);

    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-play')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('room-expanded-activity')),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(LiveRoomScreen), findsOneWidget);
    expect(find.byKey(const ValueKey('room-expanded-activity')), findsNothing);
    expect(voice.roomId, 'room');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'live listener votes in roomy rail without opening game or losing draft',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? vote;
      final writes = <Map<String, dynamic>>[];
      Map<String, dynamic> snapshot() {
        final data = _joinedRoomJson(
          role: 'LISTENER',
          comments: [_commentJson(0)],
        );
        final engagement = data['snapshot']['engagement'] as Map;
        engagement['poll'] = {
          'id': 'poll-1',
          'status': 'OPEN',
          'question': 'Which topic next?',
          'optionA': 'Travel',
          'optionB': 'Music',
          'resultsHidden': true,
          'countA': vote == 'A' ? 99 : 42,
          'countB': vote == 'B' ? 1 : 0,
        };
        engagement['myPollVote'] = vote;
        return data;
      }

      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          if (request.url.path.endsWith('/activity/poll/vote')) {
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            vote = writes.last['choice'] as String;
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode(
              request.url.path.endsWith('/snapshot') ? snapshot() : _roomJson(),
            ),
            200,
          );
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot());
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      final inline = find.byKey(const ValueKey('room-inline-poll'));
      expect(inline, findsOneWidget);
      expect(
        find.descendant(of: inline, matching: find.text('42')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: inline,
          matching: find.byType(LinearProgressIndicator),
        ),
        findsNothing,
      );
      final comment = find.byKey(const ValueKey('room-comment-composer-room'));
      expect(comment, findsOneWidget);
      await tester.enterText(comment, 'Draft');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('room-inline-poll-option-0')));
      await tester.pumpAndSettle();
      expect(writes, [
        {'id': 'poll-1', 'choice': 'A'},
      ]);
      expect(voice.joined!.snapshot['engagement']['myPollVote'], 'A');
      expect(
        find.descendant(of: inline, matching: find.text('99')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('room-expanded-poll')), findsNothing);
      expect(voice.roomId, 'room');
      expect(find.text('Draft'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(inline, findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(inline, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'live listener answers quiz inline without opening game or losing draft',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      int? guess;
      final writes = <Map<String, dynamic>>[];
      Map<String, dynamic> snapshot() {
        final data = _joinedRoomJson(
          role: 'LISTENER',
          comments: [_commentJson(0)],
        );
        final engagement = data['snapshot']['engagement'] as Map;
        engagement['activity'] = {
          'id': 'quiz-1',
          'type': 'QUIZ_ROUND',
          'prompt': 'Choose an expression',
          'options': ['Break the ice', 'Hit the road', 'Under the weather'],
        };
        engagement['myGuess'] = guess;
        return data;
      }

      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          if (request.url.path.endsWith('/activity/guess')) {
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            guess = writes.last['choice'] as int;
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode(
              request.url.path.endsWith('/snapshot') ? snapshot() : _roomJson(),
            ),
            200,
          );
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot());
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      final inline = find.byKey(const ValueKey('room-inline-game'));
      expect(inline, findsOneWidget);
      final comment = find.byKey(const ValueKey('room-comment-composer-room'));
      expect(comment, findsOneWidget);
      await tester.enterText(comment, 'Draft');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('room-inline-game-option-0')));
      await tester.pumpAndSettle();
      expect(writes, [
        {'id': 'quiz-1', 'choice': 0},
      ]);
      expect(voice.joined!.snapshot['engagement']['myGuess'], 0);
      expect(
        find.byKey(const ValueKey('room-expanded-activity')),
        findsNothing,
      );
      expect(voice.roomId, 'room');
      expect(find.text('Draft'), findsOneWidget);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(inline, findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(inline, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'named polls disclose visibility before voting and suppress hidden identities',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var hidden = true;
      final writes = <Map<String, dynamic>>[];
      Map<String, dynamic> snapshot() {
        final data = _joinedRoomJson(role: 'LISTENER');
        data['snapshot']['engagement']['poll'] = {
          'id': 'poll-named',
          'status': 'OPEN',
          'question': 'Next topic?',
          'optionA': 'Food',
          'optionB': 'Travel',
          'countA': 1,
          'countB': 0,
          'anonymous': false,
          'resultsHidden': hidden,
          'votersA': ['host'],
          'votersB': [],
        };
        return data;
      }

      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          if (request.url.path.endsWith('/activity/poll/vote')) {
            writes.add(jsonDecode(request.body) as Map<String, dynamic>);
            return http.Response('', 204);
          }
          return http.Response(
            jsonEncode(
              request.url.path.endsWith('/snapshot') ? snapshot() : _roomJson(),
            ),
            200,
          );
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot());
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-inline-poll')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('room-poll-strip')));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('room-expanded-poll'));
      expect(
        find.descendant(
          of: panel,
          matching: find.text('Your name will be visible with your vote.'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: panel, matching: find.text('Host')),
        findsNothing,
      );
      expect(writes, isEmpty);
      hidden = false;
      voice.updateRoom(snapshot());
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: panel, matching: find.text('Host')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('room-poll-option-A')));
      await tester.pumpAndSettle();
      expect(writes, [
        {'id': 'poll-named', 'choice': 'A'},
      ]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'native poll action selects the poll directly when a quiz is also live',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final data = _joinedRoomJson(
        role: 'LISTENER',
        activity: {
          'id': 'quiz',
          'type': 'QUIZ_ROUND',
          'prompt': 'Which expression?',
          'options': ['Break the ice', 'Hit the road'],
        },
      );
      (data['snapshot']['engagement'] as Map)['poll'] = {
        'id': 'poll-1',
        'status': 'OPEN',
        'question': 'Which topic next?',
        'optionA': 'Travel',
        'optionB': 'Music',
        'countA': 0,
        'countB': 0,
      };
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient(
          (request) async => http.Response(jsonEncode(data), 200),
        ),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(data)
        ..draft = 'keep my conversation draft';
      addTearDown(voice.dispose);
      await tester.pumpWidget(
        _roomApp(api: api, voice: voice, openActivity: true, openPoll: true),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('room-expanded-poll')), findsOneWidget);
      expect(find.text('Which topic next?'), findsWidgets);
      expect(voice.draft, 'keep my conversation draft');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('listeners can switch between a live game and poll and vote', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? vote;
    bool pollOpen = true;
    Map<String, dynamic> snapshot() {
      final data = _joinedRoomJson(
        role: 'LISTENER',
        comments: [_commentJson(0)],
        activity: {
          'id': 'quiz',
          'type': 'QUIZ_ROUND',
          'prompt': 'Which expression starts a conversation?',
          'options': ['Break the ice', 'Hit the road'],
        },
      );
      final engagement = data['snapshot']['engagement'] as Map;
      engagement['poll'] = {
        'id': 'poll-1',
        'status': pollOpen ? 'OPEN' : 'CLOSED',
        'resultsHidden': pollOpen,
        'question': 'Which topic next?',
        'optionA': 'Travel',
        'optionB': 'Music',
        'countA': vote == 'A' ? 1 : 0,
        'countB': vote == 'B' ? 1 : 0,
      };
      engagement['myPollVote'] = vote;
      return data;
    }

    final writes = <Map<String, dynamic>>[];
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient((request) async {
        if (request.url.path.endsWith('/activity/poll/vote')) {
          writes.add(jsonDecode(request.body) as Map<String, dynamic>);
          vote = writes.last['choice'] as String;
          return http.Response('', 204);
        }
        return http.Response(
          jsonEncode(
            request.url.path.endsWith('/snapshot') ? snapshot() : _roomJson(),
          ),
          200,
        );
      }),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(snapshot());
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();

    final gameStrip = find.byKey(const ValueKey('room-activity-strip'));
    expect(gameStrip, findsOneWidget);
    expect(
      find.text('Which expression starts a conversation?'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('room-expanded-poll')), findsNothing);
    final switcher = find.byKey(const ValueKey('room-switch-activity'));
    await tester.tap(switcher);
    await tester.pumpAndSettle();
    final pollStrip = find.byKey(const ValueKey('room-poll-strip'));
    expect(pollStrip, findsOneWidget);
    await tester.tap(pollStrip);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-expanded-poll')), findsOneWidget);
    expect(
      tester.widget(find.byKey(const ValueKey('room-expanded-poll'))),
      isA<Card>(),
    );
    expect(find.byTooltip('Close voting'), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('room-expanded-poll')),
        matching: find.byType(LinearProgressIndicator),
      ),
      findsNothing,
    );
    final option = find.byKey(const ValueKey('room-poll-option-A'));
    await tester.ensureVisible(option);
    expect(tester.getSize(option).height, greaterThanOrEqualTo(48));
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(writes, [
      {'id': 'poll-1', 'choice': 'A'},
    ]);
    expect(voice.joined!.snapshot['engagement']['myPollVote'], 'A');
    expect(
      find.descendant(of: option, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
    expect(tester.widget<OutlinedButton>(option).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(option).isSelected, isTrue);
    final other = find.byKey(const ValueKey('room-poll-option-B'));
    expect(tester.widget<OutlinedButton>(other).onPressed, isNotNull);
    await tester.ensureVisible(other);
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(writes.last, {'id': 'poll-1', 'choice': 'B'});
    expect(writes, hasLength(2));

    pollOpen = false;
    voice.updateRoom(snapshot());
    await tester.pumpAndSettle();
    expect(find.text('Results ready'), findsOneWidget);
    expect(tester.widget(other), isA<Material>());
    expect(
      find.descendant(of: other, matching: find.text('1')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: other, matching: find.byIcon(Icons.check_circle)),
      findsOneWidget,
    );
    final actions = LiveActivityActions(voice, EngagementApi(api));
    expect(await actions.vote('poll-1', 'A'), isFalse);
    expect(await actions.vote('old-poll', 'A'), isFalse);
    expect(writes, hasLength(2));
    await tester.tap(switcher);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('room-expanded-activity')),
      findsOneWidget,
    );
    expect(voice.roomId, 'room');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a realtime activity does not take focus from a comment', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(_joinedRoomJson());
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    final composer = find.descendant(
      of: find.byType(RoomCommentComposer),
      matching: find.byType(TextField),
    );
    await tester.enterText(composer, 'Still writing');
    final micWasOn = voice.micOn;
    tester.view.viewInsets = const FakeViewPadding(bottom: 235);
    await tester.pumpAndSettle();
    voice.updateRoom(
      _joinedRoomJson(
        activity: {
          'id': 'hot-1',
          'type': 'HOT_SEAT',
          'speakerUserId': 'host',
          'prompt': 'What are you learning?',
        },
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<TextField>(composer).focusNode!.hasFocus, isTrue);
    expect(voice.draft, 'Still writing');
    expect(voice.micOn, micWasOn);
    expect(find.byKey(const ValueKey('room-expanded-activity')), findsNothing);
    expect(tester.takeException(), isNull);

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('room-activity-strip'));
    expect(
      find.descendant(of: strip, matching: find.text('Your turn')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('room-activity-turn-mark')),
      findsOneWidget,
    );
  });

  testWidgets(
    'live eight-speaker game rail sends only confirmed host hint commands',
    (tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var hintUsed = false;
      var host = true;
      final writes = <http.Request>[];
      Map<String, dynamic> snapshot() {
        final json = _joinedRoomJson(
          role: host ? 'HOST' : 'LISTENER',
          activity: {
            'id': 'word-1',
            'type': 'WORD_CHALLENGE',
            'authorId': host ? 'host' : 'speaker-1',
            'prompt': 'A place to borrow books',
            'wordMask': hintUsed ? 'l _ _ _ _ _ _' : '_ _ _ _ _ _ _',
            'canRevealWordHint': !hintUsed,
          },
        );
        (json['room'] as Map)['maxStageSeats'] = 8;
        (json['snapshot'] as Map)['speakers'] = [
          {'userId': 'host', 'displayName': 'Host'},
          for (var i = 1; i < 8; i++)
            {'userId': 'speaker-$i', 'displayName': 'Speaker $i'},
        ];
        return json;
      }

      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          if (request.method == 'POST') {
            writes.add(request);
            hintUsed = true;
            return http.Response('{}', 200);
          }
          return http.Response(
            jsonEncode(
              request.url.path.endsWith('/snapshot')
                  ? snapshot()
                  : snapshot()['room'],
            ),
            200,
          );
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(snapshot());
      addTearDown(voice.dispose);
      await tester.pumpWidget(_roomApp(api: api, voice: voice));
      await tester.pumpAndSettle();
      final y = [
        for (final id in ['host', for (var i = 1; i < 8; i++) 'speaker-$i'])
          tester.getTopLeft(find.byKey(ValueKey('room-game-speaker-$id'))).dy,
      ];
      expect(y.toSet(), hasLength(1));
      final hint = find.byKey(const ValueKey('word-clue-quick-hint'));
      await tester.tap(hint);
      await tester.pumpAndSettle();
      expect(writes.single.url.path, endsWith('/activity/word-hint'));
      expect(jsonDecode(writes.single.body), {'id': 'word-1'});
      expect(
        find.bySemanticsLabel('Hidden word: l _ _ _ _ _ _'),
        findsOneWidget,
      );
      expect(hint, findsNothing);
      host = false;
      voice.updateRoom(snapshot());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('word-clue-quick-reveal')),
        findsNothing,
      );
      expect(writes, hasLength(1));
      expect(voice.connected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('room termination dismisses its host sheet and explains exit', (
    tester,
  ) async {
    final api = ApiClient(
      origin: Uri.https('rooms.test'),
      client: MockClient(
        (_) async => http.Response(jsonEncode(_roomJson()), 200),
      ),
      accessToken: () async => 'token',
    );
    addTearDown(api.client.close);
    final voice = _ConnectedVoice(RoomApi(api))
      ..roomId = 'room'
      ..fresh = true
      ..joined = JoinedRoom.fromJson(_joinedRoomJson());
    addTearDown(voice.dispose);
    await tester.pumpWidget(_roomApp(api: api, voice: voice));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('room-header-host-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Room settings'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);

    voice.endRoom();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Room ended'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Arabic room dock and comments controls fit at 320dp',
    (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          if (request.method == 'GET' && request.url.path.endsWith('/room')) {
            return http.Response(
              jsonEncode(_roomJson()),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('', 204);
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(_joinedRoomJson());
      addTearDown(voice.dispose);

      await tester.pumpWidget(
        _roomApp(
          api: api,
          voice: voice,
          locale: const Locale('ar'),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.byType(SegmentedButton<LiveRoomFocus>), findsNothing);
      // At 320dp and 200% text, the activity shortcut is intentionally
      // under More, not an additional dock button. Test the actual action.
      expect(find.byKey(const ValueKey('room-play')), findsNothing);
      final comments = find.byKey(const ValueKey('room-toggle-comments-focus'));
      expect(comments.hitTestable(), findsOneWidget);
      final more = find.byKey(const ValueKey('room-toolbar-more'));
      expect(more.hitTestable(), findsOneWidget);
      await tester.tap(more);
      await tester.pumpAndSettle();
      final start = find.text('بدء نشاط');
      expect(start, findsOneWidget);
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      final editor = find.byType(ActivityEditor);
      expect(editor, findsOneWidget);
      expect(tester.takeException(), isNull);
      final labels = AppLocalizations.of(tester.element(editor))!;
      final customize = find.text(labels.activityCustomize);
      if (customize.evaluate().isNotEmpty) {
        await tester.ensureVisible(customize);
        await tester.tap(customize);
        await tester.pumpAndSettle();
      }
      final hotSeat = find.widgetWithText(ChoiceChip, labels.hotSeat);
      await tester.ensureVisible(hotSeat);
      await tester.tap(hotSeat);
      await tester.pumpAndSettle();
      final duration = find.byKey(
        const ValueKey(('duration', RoomActivity.hotSeat)),
      );
      await tester.ensureVisible(duration);
      await tester.tap(duration);
      await tester.pumpAndSettle();
      final sixty = find.text(labels.activityDurationSeconds(60)).last;
      await tester.tap(sixty);
      await tester.pumpAndSettle();
      expect(tester.state<FormFieldState<int>>(duration).value, 60);
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(comments.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(voice.roomId, 'room');
      expect(voice.connected, isTrue);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets(
    'minimizing returns to the previous route and keeps LiveKit state',
    (tester) async {
      final requests = <http.Request>[];
      final api = ApiClient(
        origin: Uri.https('rooms.test'),
        client: MockClient((request) async {
          requests.add(request);
          if (request.method == 'GET' && request.url.path.endsWith('/room')) {
            return http.Response(
              jsonEncode(_roomJson()),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('', 204);
        }),
        accessToken: () async => 'token',
      );
      addTearDown(api.client.close);
      final voice = _ConnectedVoice(RoomApi(api))
        ..roomId = 'room'
        ..fresh = true
        ..joined = JoinedRoom.fromJson(_joinedRoomJson());
      addTearDown(voice.dispose);

      late GoRouter router;
      router = GoRouter(
        initialLocation: '/rooms',
        routes: [
          GoRoute(
            path: '/rooms',
            builder: (context, state) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => router.push('/room/room'),
                  child: const Text('Open room'),
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/room/:id',
            builder: (context, state) =>
                LiveRoomScreen(state.pathParameters['id']!),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            roomClientProvider.overrideWithValue(api),
            liveVoiceProvider.overrideWithValue(voice),
            memberProfileProvider.overrideWith(_ProfileController.new),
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
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
          ),
        ),
      );
      await tester.tap(find.text('Open room'));
      await tester.pumpAndSettle();
      expect(find.byType(LiveRoomScreen), findsOneWidget);

      await tester.tap(find.byTooltip('Minimize room'));
      await tester.pumpAndSettle();

      expect(router.routeInformationProvider.value.uri.path, '/rooms');
      expect(voice.roomId, 'room');
      expect(voice.connected, isTrue);
      expect(requests.map((request) => request.method), ['GET']);
    },
  );
}
