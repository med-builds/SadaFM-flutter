import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart';
import '../../../core/audio/audio_focus_coordinator.dart';
import '../../../core/routing/app_router.dart';
import '../models/room_realtime_events.dart';

/// Adapter interface backed by Pigeon-generated `RoomAudioHostApi`.
abstract interface class NativeRoomAudioController {
  Future<void> startRoomAudio({
    required String roomId,
    required String roomTitle,
    required bool isOnStage,
    required bool isMuted,
  });

  Future<void> updateRoomAudio({
    required String roomTitle,
    required bool isOnStage,
    required bool isMuted,
  });

  Future<void> stopRoomAudio();
  Future<void> setSpeakerphone({required bool enabled});
}

final class LiveRoomConnectionState {
  const LiveRoomConnectionState({
    this.roomId,
    this.roomTitle,
    this.connected = false,
    this.reconnecting = false,
    this.isOnStage = false,
    this.isMuted = true,
    this.interrupted = false,
    this.activeSpeakerIds = const {},
  });

  final String? roomId;
  final String? roomTitle;
  final bool connected;
  final bool reconnecting;
  final bool isOnStage;
  final bool isMuted;
  final bool interrupted;
  final Set<String> activeSpeakerIds;

  LiveRoomConnectionState copyWith({
    String? roomId,
    String? roomTitle,
    bool? connected,
    bool? reconnecting,
    bool? isOnStage,
    bool? isMuted,
    bool? interrupted,
    Set<String>? activeSpeakerIds,
  }) {
    return LiveRoomConnectionState(
      roomId: roomId ?? this.roomId,
      roomTitle: roomTitle ?? this.roomTitle,
      connected: connected ?? this.connected,
      reconnecting: reconnecting ?? this.reconnecting,
      isOnStage: isOnStage ?? this.isOnStage,
      isMuted: isMuted ?? this.isMuted,
      interrupted: interrupted ?? this.interrupted,
      activeSpeakerIds: activeSpeakerIds ?? this.activeSpeakerIds,
    );
  }
}

/// Top-level `keepAlive` LiveKit engine matching `livekit-connector.ts`.
///
/// Always joins listen-first (`DESIGN.md`), keeps audio alive across route
/// navigation, tracks active speakers, and coordinates with `AudioFocusCoordinator` + OS CallKit/FGS.
final class LiveKitRoomEngine extends Notifier<LiveRoomConnectionState> {
  Room? _room;
  EventsListener<RoomEvent>? _listener;
  late final StreamController<RoomRealtimeEvent> _roomEvents;
  late final StreamController<ChatRealtimeEvent> _chatEvents;

  Stream<RoomRealtimeEvent> get roomEvents => _roomEvents.stream;
  Stream<ChatRealtimeEvent> get chatEvents => _chatEvents.stream;

  NativeRoomAudioController get _nativeAudio =>
      ref.read(nativeRoomAudioControllerProvider);

  @override
  LiveRoomConnectionState build() {
    _roomEvents = StreamController<RoomRealtimeEvent>.broadcast();
    _chatEvents = StreamController<ChatRealtimeEvent>.broadcast();

    ref.read(audioFocusCoordinatorProvider.notifier).registerHandlers(
          muteLiveRoomMic: () => unawaited(setMuted(true)),
        );

    ref.onDispose(() {
      unawaited(leave());
      unawaited(_roomEvents.close());
      unawaited(_chatEvents.close());
    });

    return const LiveRoomConnectionState();
  }

  /// Joins the LiveKit room as a muted listener first (never auto-enables mic).
  Future<void> join({
    required String roomId,
    required String roomTitle,
    required String livekitUrl,
    required String token,
  }) async {
    await leave();

    ref.read(audioFocusCoordinatorProvider.notifier).claimForLiveRoom();
    await _nativeAudio.startRoomAudio(
      roomId: roomId,
      roomTitle: roomTitle,
      isOnStage: false,
      isMuted: true,
    );

    final room = Room(
      roomOptions: const RoomOptions(
        adaptiveStream: true,
        dynacast: true,
        defaultAudioCaptureOptions: AudioCaptureOptions(
          echoCancellation: true,
          noiseSuppression: true,
          autoGainControl: true,
        ),
        defaultAudioPublishOptions: AudioPublishOptions(
          dtx: true,
          red: true,
          encoding: AudioEncoding.presetSpeech,
        ),
      ),
    );

    _room = room;
    _bindListeners(room);

    await room.connect(livekitUrl, token);
    if (!ref.mounted) return;
    ref.read(activeRoomIdProvider.notifier).setRoomId(roomId);

    state = LiveRoomConnectionState(
      roomId: roomId,
      roomTitle: roomTitle,
      connected: true,
      isOnStage: false,
      isMuted: true,
    );
  }

  /// Promotes or demotes local stage participation and updates OS foreground type.
  Future<void> setOnStage(bool onStage) async {
    final room = _room;
    if (room == null) return;

    if (!onStage) {
      await room.localParticipant?.setMicrophoneEnabled(false);
    }
    if (!ref.mounted) return;

    state = state.copyWith(
      isOnStage: onStage,
      isMuted: onStage ? state.isMuted : true,
    );

    await _nativeAudio.updateRoomAudio(
      roomTitle: state.roomTitle ?? 'Live room',
      isOnStage: state.isOnStage,
      isMuted: state.isMuted,
    );
  }

  /// Requests microphone only when the user explicitly unmutes on stage.
  Future<void> setMuted(bool muted) async {
    final room = _room;
    if (room == null || !state.isOnStage) return;

    if (!muted) {
      ref.read(audioFocusCoordinatorProvider.notifier).claimForLiveRoom();
    }
    await room.localParticipant?.setMicrophoneEnabled(!muted);
    if (!ref.mounted) return;
    state = state.copyWith(isMuted: muted);

    await _nativeAudio.updateRoomAudio(
      roomTitle: state.roomTitle ?? 'Live room',
      isOnStage: state.isOnStage,
      isMuted: muted,
    );
  }

  /// Handles phone call or Siri/Assistant interruptions cleanly.
  Future<void> handleOsInterruption(bool interrupted) async {
    if (!ref.mounted) return;
    state = state.copyWith(interrupted: interrupted);
    if (interrupted && state.isOnStage && !state.isMuted) {
      await setMuted(true);
    }
  }

  /// Publishes a live reaction event over the `room-events` LiveKit data channel.
  Future<void> publishReaction(String reactionWireValue) async {
    final participant = _room?.localParticipant;
    if (participant == null) return;
    final payload = utf8.encode(
      jsonEncode({
        'type': 'reaction',
        'reaction': reactionWireValue,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
      }),
    );
    await participant.publishData(
      payload,
      reliable: false,
      topic: RoomDataTopics.roomEvents,
    );
  }

  Future<void> leave() async {
    await _listener?.dispose();
    _listener = null;
    await _room?.disconnect();
    await _room?.dispose();
    _room = null;

    if (ref.mounted) {
      ref.read(activeRoomIdProvider.notifier).setRoomId(null);
      ref
          .read(audioFocusCoordinatorProvider.notifier)
          .release(AudioOwner.liveRoom);
    }
    await _nativeAudio.stopRoomAudio();

    if (ref.mounted) {
      state = const LiveRoomConnectionState();
    }
  }

  void _bindListeners(Room room) {
    final listener = room.createListener();
    _listener = listener;

    listener
      ..on<RoomReconnectingEvent>((_) {
        if (ref.mounted) state = state.copyWith(reconnecting: true);
      })
      ..on<RoomReconnectedEvent>((_) {
        if (ref.mounted) {
          state = state.copyWith(reconnecting: false, connected: true);
        }
      })
      ..on<RoomDisconnectedEvent>((_) {
        unawaited(leave());
      })
      ..on<ActiveSpeakersChangedEvent>((event) {
        if (!ref.mounted) return;
        final ids = event.speakers.map((p) => p.identity).toSet();
        state = state.copyWith(activeSpeakerIds: ids);
      })
      ..on<DataReceivedEvent>((event) {
        _dispatchDataPacket(event.topic, event.data);
      });
  }

  void _dispatchDataPacket(String? topic, List<int> bytes) {
    Map<String, Object?>? json;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map) json = decoded.cast<String, Object?>();
    } catch (_) {
      return;
    }
    if (json == null) return;

    switch (topic) {
      case RoomDataTopics.roomEvents:
        if (!_roomEvents.isClosed) {
          _roomEvents.add(RoomRealtimeEvent.fromJson(json));
        }
      case RoomDataTopics.chatEvents:
        if (!_chatEvents.isClosed) {
          _chatEvents.add(ChatRealtimeEvent.fromJson(json));
        }
      default:
        break;
    }
  }
}

final nativeRoomAudioControllerProvider =
    Provider<NativeRoomAudioController>((ref) {
  throw UnimplementedError(
    'Override with a NativeRoomAudioController backed by Pigeon RoomAudioHostApi.',
  );
});

final liveKitRoomEngineProvider =
    NotifierProvider<LiveKitRoomEngine, LiveRoomConnectionState>(
  LiveKitRoomEngine.new,
);
