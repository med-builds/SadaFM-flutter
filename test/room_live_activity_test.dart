import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_live_activity_provider.dart';

void main() {
  RoomLiveActivityStatus state({
    bool fresh = true,
    bool reconnecting = false,
    bool listener = false,
    bool microphoneOn = false,
    int? invitation,
    int? microMic,
    bool yourTurn = false,
    int? turn,
    String? speakerName,
    String? speakerAvatar,
    int? speakerEnergy,
    RoomLiveActivityKind? activityKind,
    RoomLiveResponse? response,
    bool localSpeaker = false,
  }) => selectRoomLiveActivity(
    fresh: fresh,
    reconnecting: reconnecting,
    listener: listener,
    microphoneOn: microphoneOn,
    nowMillis: 1000,
    inviteDeadline: invitation,
    microMicDeadline: microMic,
    yourTurn: yourTurn,
    turnDeadline: turn,
    speakerName: speakerName,
    speakerAvatar: speakerAvatar,
    speakerEnergy: speakerEnergy,
    activityKind: activityKind,
    response: response,
    localSpeaker: localSpeaker,
  );

  test(
    'connection and explicit microphone state outrank stale invitations',
    () {
      expect(state(listener: true).phase, RoomLiveActivityPhase.listening);
      expect(state().phase, RoomLiveActivityPhase.muted);
      expect(state(microphoneOn: true).phase, RoomLiveActivityPhase.speaking);
      final reconnecting = state(
        fresh: false,
        listener: true,
        microphoneOn: true,
        invitation: 2000,
      );
      expect(reconnecting.phase, RoomLiveActivityPhase.reconnecting);
      expect(reconnecting.deadlineMillis, isNull);
      // Do not falsely claim the microphone stopped before LiveKit confirms.
      expect(reconnecting.microphoneOn, isTrue);
    },
  );

  test('only confirmed aggregate context is published', () {
    final active = selectRoomLiveActivity(
      fresh: true,
      reconnecting: false,
      listener: true,
      microphoneOn: false,
      nowMillis: 1000,
      language: 'en',
      participantCount: 8,
    );
    expect(active.language, 'en');
    expect(active.participantCount, 8);
    final stale = selectRoomLiveActivity(
      fresh: false,
      reconnecting: true,
      listener: true,
      microphoneOn: false,
      nowMillis: 1000,
      language: 'en',
      participantCount: 8,
    );
    expect(stale.language, isNull);
    expect(stale.participantCount, isNull);
    final invalid = selectRoomLiveActivity(
      fresh: true,
      reconnecting: false,
      listener: true,
      microphoneOn: false,
      nowMillis: 1000,
      language: 'private-title',
      participantCount: -2,
    );
    expect(invalid.language, isNull);
    expect(invalid.participantCount, isNull);
  });

  test('timed progress and elevated role require confirmed room state', () {
    RoomLiveActivityStatus timed({bool fresh = true, int start = 500}) =>
        selectRoomLiveActivity(
          fresh: fresh,
          reconnecting: !fresh,
          listener: false,
          microphoneOn: true,
          nowMillis: 1000,
          microMicDeadline: 2000,
          microMicStartedAt: start,
          roleBadge: 'host',
        );
    expect(timed().timerStartedAtMillis, 500);
    expect(timed().roleBadge, 'host');
    expect(timed(start: 2100).timerStartedAtMillis, isNull);
    expect(timed(fresh: false).timerStartedAtMillis, isNull);
    expect(timed(fresh: false).roleBadge, isNull);
  });

  test('only live targeted invites, timed seats and turns are surfaced', () {
    expect(
      state(listener: true, invitation: 2000).phase,
      RoomLiveActivityPhase.stageInvite,
    );
    expect(
      state(listener: true, invitation: 999).phase,
      RoomLiveActivityPhase.listening,
    );
    expect(
      state(invitation: 2000, microMic: 3000, yourTurn: true).phase,
      RoomLiveActivityPhase.microMic,
    );
    expect(state(yourTurn: true, turn: 2000).deadlineMillis, 2000);
    expect(
      state(yourTurn: true, turn: 1000).phase,
      RoomLiveActivityPhase.muted,
    );
  });

  test('speaker name is bounded and removed when room state is stale', () {
    expect(state(speakerName: '  أمينة  ').speakerName, 'أمينة');
    expect(state(speakerName: '\u202eA\nmina').speakerName, 'Amina');
    expect(state(speakerName: 'x' * 70).speakerName?.length, 48);
    expect(state(fresh: false, speakerName: 'Amina').speakerName, isNull);
    expect(state(reconnecting: true, speakerName: 'Amina').speakerName, isNull);
  });

  test(
    'speaker changes publish once and silence clears the private label',
    () async {
      final writes = <Map>[];
      final bridge = RoomLiveActivityBridge(
        enabled: true,
        send: (method, args) async {
          if (method == 'sync') writes.add(args as Map);
        },
      );
      addTearDown(bridge.dispose);
      final owner = Object();
      void sync(String? name) => bridge.sync(
        owner,
        'room',
        state(listener: true, speakerName: name),
        refresh: () {},
      );
      sync('Amina');
      await bridge.settled;
      expect(writes.single['speakerName'], 'Amina');
      expect(
        writes.single['speakerExpiresAt'],
        greaterThan(DateTime.now().millisecondsSinceEpoch),
      );
      sync('Amina');
      await bridge.settled;
      expect(writes, hasLength(1));
      sync('Sam');
      await bridge.settled;
      expect(writes.last['speakerName'], 'Sam');
      sync(null);
      await bridge.settled;
      expect(writes.last.containsKey('speakerName'), isFalse);
      expect(writes.last.containsKey('speakerExpiresAt'), isFalse);
    },
  );

  test(
    'one private activity across updates, and links expire on leave',
    () async {
      final writes = <(String, Object?)>[];
      final bridge = RoomLiveActivityBridge(
        enabled: true,
        send: (method, args) async => writes.add((method, args)),
      );
      addTearDown(bridge.dispose);
      final owner = Object();
      final otherAccount = Object();
      void update(Object owner, RoomLiveActivityStatus status) =>
          bridge.sync(owner, 'private-room', status, refresh: () {});
      update(owner, state());
      await bridge.settled;
      final first = writes.single.$2 as Map;
      expect(
        first.keys,
        unorderedEquals([
          'token',
          'startedAt',
          'phase',
          'microphoneOn',
          'deadline',
        ]),
      );
      final token = first['token'] as String;
      expect(bridge.resolve(owner, token), 'private-room');
      expect(bridge.resolve(otherAccount, token), isNull);
      update(owner, state());
      await bridge.settled;
      expect(writes, hasLength(1));
      update(owner, state(microphoneOn: true));
      await bridge.settled;
      expect((writes.last.$2 as Map)['token'], token);
      expect((writes.last.$2 as Map)['startedAt'], first['startedAt']);
      update(otherAccount, state());
      await bridge.settled;
      final newToken = (writes.last.$2 as Map)['token'] as String;
      expect(newToken, isNot(token));
      bridge.end(
        owner,
      ); // Disposing the old provider must not end the new room.
      await bridge.settled;
      expect(bridge.resolve(otherAccount, newToken), 'private-room');
      expect(bridge.resolve(otherAccount, token), isNull);
      bridge.end(otherAccount);
      await bridge.settled;
      expect(writes.last, ('end', null));
      expect(bridge.resolve(otherAccount, newToken), isNull);
    },
  );

  test(
    'native writes serialize and ignore an obsolete queued update',
    () async {
      final writes = <String>[];
      final started = Completer<void>();
      final waiting = Completer<void>();
      final bridge = RoomLiveActivityBridge(
        enabled: true,
        send: (method, arguments) async {
          writes.add(method);
          if (!started.isCompleted) {
            started.complete();
            await waiting.future;
            throw PlatformException(code: 'disabled');
          }
        },
      );
      addTearDown(bridge.dispose);
      final owner = Object();
      bridge.sync(owner, 'room', state(), refresh: () {});
      await started.future;
      bridge.sync(owner, 'room', state(microphoneOn: true), refresh: () {});
      bridge.end(owner);
      waiting.complete();
      await bridge.settled;
      expect(writes, ['sync', 'end']);
    },
  );

  test('portrait is never exported as a URL; late portraits cannot replace the speaker', () async {
    final writes = <Map>[];
    final first = Completer<Uint8List?>();
    final second = Completer<Uint8List?>();
    final bridge = RoomLiveActivityBridge(
      enabled: true,
      send: (method, args) async {
        if (method == 'sync') writes.add(args as Map);
      },
      loadPortrait: (url, _) => url == 'first' ? first.future : second.future,
    );
    addTearDown(bridge.dispose);
    final owner = Object();
    void sync(String? name, String? url) => bridge.sync(
      owner,
      'room',
      state(speakerName: name, speakerAvatar: url),
      refresh: () {},
    );
    sync('Amina', 'first');
    await bridge.settled;
    sync('Sam', 'second');
    await bridge.settled;
    first.complete(Uint8List.fromList([1, 2]));
    await Future<void>.delayed(Duration.zero);
    await bridge.settled;
    expect(writes.last['speakerName'], 'Sam');
    expect(writes.last.containsKey('speakerPortrait'), isFalse);
    expect(writes.last.containsKey('speakerAvatar'), isFalse);
    second.complete(Uint8List.fromList([3, 4]));
    await Future<void>.delayed(Duration.zero);
    await bridge.settled;
    expect(writes.last['speakerPortrait'], [3, 4]);
    sync(null, null);
    await bridge.settled;
    expect(writes.last.containsKey('speakerPortrait'), isFalse);
    sync('Amina', 'first');
    await bridge.settled;
    expect(writes.last['speakerPortrait'], [1, 2]);
    bridge.end(owner);
    await bridge.settled;
    expect(
      state(
        fresh: false,
        speakerName: 'Sam',
        speakerAvatar: 'second',
      ).speakerAvatar,
      isNull,
    );
  });

  test(
    'portrait request from previous session cannot publish to a new room',
    () async {
      final pending = Completer<Uint8List?>();
      final writes = <Map>[];
      final bridge = RoomLiveActivityBridge(
        enabled: true,
        send: (method, args) async {
          if (method == 'sync') writes.add(args as Map);
        },
        loadPortrait: (_, _) => pending.future,
      );
      addTearDown(bridge.dispose);
      final owner = Object();
      bridge.sync(
        owner,
        'old',
        state(speakerName: 'Amina', speakerAvatar: 'a'),
        refresh: () {},
      );
      await bridge.settled;
      bridge.sync(owner, 'new', state(speakerName: 'Sam'), refresh: () {});
      await bridge.settled;
      pending.complete(Uint8List.fromList([1]));
      await Future<void>.delayed(Duration.zero);
      await bridge.settled;
      expect(writes, hasLength(2));
      expect(writes.last['speakerName'], 'Sam');
      expect(writes.last.containsKey('speakerPortrait'), isFalse);
    },
  );

  test('voice level bands are bounded and require a confirmed speaker', () {
    expect([0.0, .12, .3, .6, 1.0].map(quantizeRoomVoiceEnergy), [
      1,
      2,
      3,
      4,
      4,
    ]);
    for (final invalid in [double.nan, double.infinity, -0.1, 1.1]) {
      expect(quantizeRoomVoiceEnergy(invalid), isNull);
    }
    expect(state(speakerName: 'Amina', speakerEnergy: 4).speakerEnergy, 4);
    expect(state(speakerName: 'Amina', speakerEnergy: 9).speakerEnergy, isNull);
    expect(state(speakerEnergy: 3).speakerEnergy, isNull);
    expect(
      state(speakerName: 'Amina', fresh: false, speakerEnergy: 3).speakerEnergy,
      isNull,
    );
    expect(
      state(
        speakerName: 'Amina',
        reconnecting: true,
        speakerEnergy: 3,
      ).speakerEnergy,
      isNull,
    );
  });

  test('only the coarse active voice band crosses the native bridge, clears on silence', () async {
    final writes = <Map>[];
    final bridge = RoomLiveActivityBridge(
      enabled: true,
      send: (method, args) async {
        if (method == 'sync') writes.add(args as Map);
      },
    );
    addTearDown(bridge.dispose);
    final owner = Object();
    void sync(String? name, int? energy) => bridge.sync(
      owner,
      'room',
      state(speakerName: name, speakerEnergy: energy),
      refresh: () {},
    );
    sync('Amina', 2);
    await bridge.settled;
    expect(writes.single['speakerEnergy'], 2);
    sync('Amina', 2);
    await bridge.settled;
    expect(writes, hasLength(1));
    sync('Jilali', 4);
    await bridge.settled;
    expect(writes.last['speakerName'], 'Jilali');
    expect(writes.last['speakerEnergy'], 4);
    sync(null, 4);
    await bridge.settled;
    expect(writes.last.containsKey('speakerEnergy'), isFalse);
  });

  test(
    'all six activity categories are bounded voice context, never prompts',
    () {
      expect(
        [
          'QUIZ_ROUND',
          'WORD_CHALLENGE',
          'HOT_SEAT',
          'TWO_TRUTHS',
          'FINISH_SENTENCE',
        ].map(liveActivityKindForType),
        [
          RoomLiveActivityKind.quiz,
          RoomLiveActivityKind.wordClue,
          RoomLiveActivityKind.hotSeat,
          RoomLiveActivityKind.twoTruths,
          RoomLiveActivityKind.storyChain,
        ],
      );
      expect(liveActivityKindForType('private prompt'), isNull);
      for (final kind in RoomLiveActivityKind.values) {
        expect(
          state(speakerName: 'Amina', activityKind: kind).activityKind,
          kind,
        );
        expect(state(activityKind: kind).activityKind, isNull);
        expect(
          state(
            fresh: false,
            speakerName: 'Amina',
            activityKind: kind,
          ).activityKind,
          isNull,
        );
        expect(
          state(
            microMic: 2000,
            speakerName: 'Amina',
            activityKind: kind,
          ).activityKind,
          isNull,
        );
        expect(
          state(
            listener: true,
            invitation: 2000,
            speakerName: 'Amina',
            activityKind: kind,
          ).activityKind,
          isNull,
        );
      }
      expect(
        state(
          yourTurn: true,
          activityKind: RoomLiveActivityKind.hotSeat,
        ).activityKind,
        RoomLiveActivityKind.hotSeat,
      );
      expect(
        state(
          microMic: 2000,
          speakerName: 'Sam',
          microphoneOn: true,
          localSpeaker: true,
        ).stageMic,
        isTrue,
      );
      expect(
        state(
          microMic: 2000,
          speakerName: 'Amina',
          microphoneOn: true,
        ).stageMic,
        isFalse,
      );
      expect(
        state(microMic: 2000, speakerName: 'Sam', localSpeaker: true).stageMic,
        isFalse,
      );
    },
  );

  test('native kind and stage mic use only validated current state', () async {
    final writes = <Map>[];
    final bridge = RoomLiveActivityBridge(
      enabled: true,
      send: (method, args) async {
        if (method == 'sync') writes.add(args as Map);
      },
    );
    addTearDown(bridge.dispose);
    final owner = Object();
    void sync(RoomLiveActivityStatus value) =>
        bridge.sync(owner, 'room', value, refresh: () {});
    sync(state(speakerName: 'Amina', activityKind: RoomLiveActivityKind.quiz));
    await bridge.settled;
    expect(writes.single['activityKind'], 'quiz');
    sync(
      state(
        microMic: 2000,
        speakerName: 'Sam',
        microphoneOn: true,
        localSpeaker: true,
      ),
    );
    await bridge.settled;
    expect(writes.last.containsKey('activityKind'), isFalse);
    expect(writes.last['stageMic'], isTrue);
    sync(state(reconnecting: true, speakerName: 'Sam', microphoneOn: true));
    await bridge.settled;
    expect(writes.last.containsKey('stageMic'), isFalse);
  });

  test('ordinary activities prioritize the earliest confirmed deadline and never expired work', () {
    final quiz = (
      kind: RoomLiveActivityKind.quiz,
      deadline: 3000,
      startedAt: 500,
    );
    final poll = (
      kind: RoomLiveActivityKind.poll,
      deadline: 2000,
      startedAt: 800,
    );
    expect(
      chooseRoomLiveResponse(nowMillis: 1000, game: quiz, poll: poll),
      poll,
    );
    expect(
      chooseRoomLiveResponse(nowMillis: 2000, game: quiz, poll: poll),
      quiz,
    );
    expect(
      chooseRoomLiveResponse(nowMillis: 3000, game: quiz, poll: poll),
      isNull,
    );
    expect(
      chooseRoomLiveResponse(
        nowMillis: 1000,
        game: (kind: quiz.kind, deadline: null, startedAt: null),
        poll: poll,
      ),
      poll,
    );
    expect(
      chooseRoomLiveResponse(
        nowMillis: 1000,
        game: (kind: quiz.kind, deadline: 2000, startedAt: 500),
        poll: poll,
      )?.kind,
      quiz.kind,
    );
  });

  test('response surfaces work without a speaker, respect higher priority and clear on stale data', () {
    final poll = (
      kind: RoomLiveActivityKind.poll,
      deadline: 2000,
      startedAt: 500,
    );
    final response = state(listener: true, response: poll);
    expect(response.phase, RoomLiveActivityPhase.activityResponse);
    expect(response.activityKind, RoomLiveActivityKind.poll);
    expect(response.deadlineMillis, 2000);
    expect(response.timerStartedAtMillis, 500);
    expect(response.speakerName, isNull);
    expect(
      state(listener: true, invitation: 3000, response: poll).phase,
      RoomLiveActivityPhase.stageInvite,
    );
    expect(
      state(microMic: 3000, response: poll).phase,
      RoomLiveActivityPhase.microMic,
    );
    expect(
      state(
        yourTurn: true,
        turn: 3000,
        response: poll,
        activityKind: RoomLiveActivityKind.hotSeat,
      ).activityKind,
      RoomLiveActivityKind.hotSeat,
    );
    expect(state(fresh: false, response: poll).activityKind, isNull);
    expect(
      state(reconnecting: true, response: poll).phase,
      RoomLiveActivityPhase.reconnecting,
    );
    expect(
      state(
        listener: true,
        response: (kind: poll.kind, deadline: 999, startedAt: 500),
      ).phase,
      RoomLiveActivityPhase.listening,
    );
    expect(
      state(response: (kind: poll.kind, deadline: null, startedAt: 500))
          .timerStartedAtMillis,
      isNull,
    );
  });

  test('action context expiry and real timer travel with the selected response, disappear after completion', () async {
    final writes = <Map>[];
    final bridge = RoomLiveActivityBridge(
      enabled: true,
      send: (method, args) async {
        if (method == 'sync') writes.add(args as Map);
      },
    );
    addTearDown(bridge.dispose);
    final owner = Object();
    void sync(RoomLiveActivityStatus value) =>
        bridge.sync(owner, 'room', value, refresh: () {});
    sync(
      state(
        listener: true,
        response: (
          kind: RoomLiveActivityKind.wordClue,
          deadline: null,
          startedAt: null,
        ),
      ),
    );
    await bridge.settled;
    expect(writes.single['phase'], 'activityResponse');
    expect(writes.single['activityKind'], 'wordClue');
    expect(writes.single['deadline'], isNull);
    expect(
      writes.single['actionExpiresAt'],
      greaterThan(DateTime.now().millisecondsSinceEpoch),
    );
    sync(state(listener: true));
    await bridge.settled;
    expect(writes.last['phase'], 'listening');
    expect(writes.last.containsKey('activityKind'), isFalse);
    expect(writes.last.containsKey('actionExpiresAt'), isFalse);
  });

  test('unsupported platforms never invoke native channels', () async {
    final bridge = RoomLiveActivityBridge(
      enabled: false,
      send: (_, _) async => fail('native Activity API must stay unused'),
    );
    bridge.sync(Object(), 'room', state(), refresh: () {});
    bridge.dispose();
    await bridge.settled;
  });
}
