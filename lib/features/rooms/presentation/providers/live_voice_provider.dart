import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/core/platform/room_audio_gate.dart';
import 'package:sadafm_mobile/features/auth/presentation/providers/session_provider.dart';
import 'package:sadafm_mobile/features/engagements/data/engagement_api.dart';
import 'package:sadafm_mobile/features/engagements/models/activity_attention.dart';
import 'package:sadafm_mobile/features/notifications/presentation/providers/push_registration.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/data/room_bluetooth_permission.dart';
import 'package:sadafm_mobile/features/rooms/models/joined_room.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';
import 'package:sadafm_mobile/features/rooms/models/room_text_constraints.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_live_activity_provider.dart';
import 'package:sadafm_mobile/features/settings/presentation/providers/account_preferences.dart';

final liveVoiceProvider = Provider.autoDispose((ref) {
  final session = LiveVoice(
    RoomApi(ref.watch(roomClientProvider)),
    bluetoothPermission: const AndroidRoomBluetoothPermission(),
    audioGate: ref.watch(roomAudioGateProvider),
    prepareRoomAudio: releaseVoiceNotesForRoom,
    startPlayback: startRoomPlayback,
    stopPlayback: stopRoomPlayback,
    onStageHandRaised: () {
      if (!ref.mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final prefs = ref.read(accountPreferencesProvider);
      if (prefs.isLoading) return;
      final confirmed = prefs.asData?.value;
      unawaited(
        playStageHandRaiseFeedback(
          sound: confirmed?.stageHandRaiseSound == true,
          vibration: confirmed?.stageHandRaiseVibration == true,
        ),
      );
    },
  );
  final activity = ref.watch(roomLiveActivityProvider);
  final push = activity.remoteEnabled
      ? ref.watch(pushRegistrationProvider)
      : null;
  void publish() {
    if (!activity.enabled) return;
    activity.sync(
      session,
      session.roomId,
      session.roomLiveActivityStatus,
      remoteApi: session.api,
      imageOrigin: Uri.tryParse(ref.read(configurationProvider).userOrigin),
      confirmedFcmToken: session.localRoomUserId == null
          ? null
          : push?.confirmedIosToken(session.localRoomUserId!),
      refresh: () {
        if (ref.mounted) session.notifyActivityDeadline();
      },
    );
  }

  session.addListener(publish);
  if (activity.enabled) session.onLiveActivityAudioChanged = publish;
  push?.addListener(publish);
  ref.onDispose(() {
    push?.removeListener(publish);
    session.removeListener(publish);
    session.onLiveActivityAudioChanged = null;
    activity.end(session);
    session.dispose();
  });
  return session;
});

/// Local system feedback only. It never publishes or changes the room audio.
Future<void> playStageHandRaiseFeedback({
  required bool sound,
  required bool vibration,
}) async {
  Future<void> optional(Future<void> Function() play) async {
    try {
      await play();
    } on PlatformException {
      // The stage request remains visible if the device cannot play it.
    } on MissingPluginException {
      // No local feedback is available on this platform.
    }
  }

  await Future.wait([
    if (sound) optional(() => SystemSound.play(SystemSoundType.click)),
    if (vibration) optional(HapticFeedback.lightImpact),
  ]);
}

abstract interface class AudioOutputPreference {
  bool get canSwitch;
  bool get speakerPreferred;
  Future<void> setSpeakerPreferred(bool preferred);
}

class LiveKitAudioOutputPreference implements AudioOutputPreference {
  const LiveKitAudioOutputPreference();

  lk.AudioManager get _manager => lk.AudioManager.instance;

  @override
  bool get canSwitch => _manager.canSwitchSpeakerphone;

  @override
  bool get speakerPreferred => _manager.isSpeakerOutputPreferred;

  @override
  Future<void> setSpeakerPreferred(bool preferred) =>
      _manager.setSpeakerOutputPreferred(preferred, force: false);
}

typedef CompletedRoomSummary = ({String title, Duration elapsed});

enum MicrophoneFailure { permissionDenied, unavailable }

/// One outgoing room comment with its own sending state, so the feed can
/// show Sending / failed-with-retry per message instead of only a global
/// busy flag. Removed as soon as the server accepts it (the refreshed
/// snapshot then carries the real message); kept, marked failed, when the
/// send fails so it can be retried with the same client message id.
class PendingRoomComment {
  PendingRoomComment({
    required this.clientMessageId,
    required this.roomId,
    required this.message,
    this.correctedContent,
    this.tip,
  });

  final String clientMessageId;
  final String roomId;

  /// Local preview (id is the client message id, never a server id).
  final RoomMessage message;
  final String? correctedContent;
  final String? tip;
  bool failed = false;
}

const _roomReactionEmojis = <String, String>{
  'THUMBS_UP': '👍',
  'HEART': '❤️',
  'LAUGH': '😂',
  'CLAP': '👏',
  'FIRE': '🔥',
  'PARTY': '🎉',
  'SMILE': '😊',
  'SPARKLES': '✨',
  'WOW': '😮',
  'THANKS': '🙏',
};

class RoomReactionBurst {
  const RoomReactionBurst(this.id, this.userId, this.reaction, this.emoji);
  final int id;
  final String userId, reaction, emoji;
}

class MicroMicInvite {
  const MicroMicInvite({
    required this.id,
    required this.inviterId,
    required this.expiresAt,
    this.note,
    this.serverExpiresAtMillis,
  });

  final String id;
  final String inviterId;

  /// Local-clock deadline, adjusted from the service's epoch milliseconds.
  final DateTime expiresAt;
  final int? serverExpiresAtMillis;
  final String? note;

  /// Round up so the UI never announces expiry during the last valid second.
  int secondsRemaining(DateTime now) =>
      (expiresAt.difference(now).inMicroseconds /
              Duration.microsecondsPerSecond)
          .ceil()
          .clamp(0, 3600);
}

class LiveVoice extends ChangeNotifier {
  LiveVoice(
    this.api, {
    lk.Room Function()? createMedia,
    AudioOutputPreference? audioOutput,
    RoomBluetoothPermission? bluetoothPermission,
    this._onStageHandRaised,
    this._audioGate,
    this._prepareRoomAudio,
    this._startPlayback,
    this._stopPlayback,
  }) : _createMedia = createMedia ?? lk.Room.new,
       _audioOutput = audioOutput ?? const LiveKitAudioOutputPreference(),
       _bluetoothPermission =
           bluetoothPermission ?? const NoopRoomBluetoothPermission();
  final RoomAudioGate? _audioGate;
  final Future<void> Function()? _prepareRoomAudio;
  final Future<void> Function()? _startPlayback, _stopPlayback;
  Future<void>? _preparingAudio, _connectingMedia;
  bool _ownsAudio = false;
  Future<void>? _releasingMedia;
  Object? _mediaReleaseFailure;
  final VoidCallback? _onStageHandRaised;
  final _handRaiseCueCooldown = Stopwatch();
  DateTime? _lastHandRaiseEvent;
  final lk.Room Function() _createMedia;
  final AudioOutputPreference _audioOutput;
  final RoomBluetoothPermission _bluetoothPermission;
  final RoomApi api;
  lk.Room? _media;
  lk.EventsListener<lk.RoomEvent>? _events;
  Timer? _timer,
      _reactionExpiry,
      _microMicInviteExpiry,
      _stageInviteExpiry,
      _seatCountdown,
      _networkModeTimer;
  Timer? _activityPacingTimer, _engagementDeadlineTimer;
  final _deadlineReads = <(String, String, int), int>{};
  Timer? _activityAudioUpdate;
  String? _activitySpeakerId;
  int? _activitySpeakerEnergy;
  int _activityEnergyAt = 0;
  final _activityEnergyClock = Stopwatch()..start();
  // Audio-level changes must not rebuild the whole room or hit the backend.
  VoidCallback? onLiveActivityAudioChanged;

  void _scheduleActivityAudioUpdate(lk.Room media) {
    if (onLiveActivityAudioChanged == null || _closed || _media != media) {
      return;
    }
    _activityAudioUpdate ??= Timer(const Duration(seconds: 1), () {
      _activityAudioUpdate = null;
      if (!_closed && _media == media) onLiveActivityAudioChanged?.call();
    });
  }

  RoomSpeaker? _confirmedSpeaker(JoinedRoom current, lk.Room media) {
    if (!fresh || !connected) {
      _activitySpeakerId = null;
      _activitySpeakerEnergy = null;
      return null;
    }
    final roster = {
      for (final speaker in current.speakers) speaker.id: speaker,
    };
    final active = <String, double>{};
    for (final participant in media.activeSpeakers) {
      final id = participant.identity;
      if (!roster.containsKey(id) ||
          current.hostMuted(id) ||
          participant.isMuted ||
          !participant.isMicrophoneEnabled() ||
          (id != media.localParticipant?.identity &&
              !media.remoteParticipants.containsKey(id))) {
        continue;
      }
      active[id] = participant.audioLevel;
    }
    // LiveKit orders by loudness; keep the current speaker during overlap
    // rather than changing the system surface for every audio-level shift.
    final previous = _activitySpeakerId;
    if (!active.containsKey(previous)) {
      _activitySpeakerId = active.keys.firstOrNull;
    }
    final sample = active[_activitySpeakerId];
    final now = _activityEnergyClock.elapsedMilliseconds;
    if (sample == null) {
      _activitySpeakerEnergy = null;
    } else if (previous != _activitySpeakerId ||
        now - _activityEnergyAt >= 4000) {
      // A change of speaker is immediate; amplitude alone is intentionally
      // sampled at most every four seconds for the OS surface.
      _activitySpeakerEnergy = quantizeRoomVoiceEnergy(sample);
      _activityEnergyAt = now;
    }
    return roster[_activitySpeakerId];
  }

  (String, String)? _pacedActivity;
  (String, int)? _attemptedDeadline;
  int _nextReactionId = 0;
  int _serverClockOffsetMillis = 0;
  bool _hasServerClock = false;
  int? _lastMicroInviteServerExpiry;
  String? _lastMicroInviteId;
  int _microInviteEventGeneration = 0;
  int? _microInviteSnapshotServerNow;
  bool _closed = false, _refreshAgain = false;
  Completer<void>? _snapshotRequest;
  Future<void>? get _snapshotInFlight => _snapshotRequest?.future;
  int _audienceRevision = 0;
  int get audienceRevision => _audienceRevision;
  bool _sendingNetworkMode = false;
  bool busy = false, fresh = false;
  bool audioOutputBusy = false;
  Object? audioOutputError;
  RoomBluetoothPermissionState bluetoothPermissionState =
      RoomBluetoothPermissionState.notRequested;
  bool bluetoothPermissionBusy = false;
  DateTime? _lastNetworkModeAttempt;
  String _reportedNetworkMode = 'OPTIMAL';
  String? _pendingNetworkMode;
  int _micIntent = 0, _snapshotEpoch = 0, _snapshotFailures = 0;
  bool _pendingMute = false, _unmuteInFlight = false;
  // Set only when the mic was fully unmuted as a reconnect began; a manual
  // mute, permission loss or terminal disconnect clears it.
  bool _restoreMicAfterReconnect = false;
  Object? error;
  String? roomId;
  ({String roomId, bool ended})? unavailableRoom;
  ({String targetUserId, int? extensionMinutes})? soloRoomIdleWarning;

  /// Local deadline for the server's 60s idle-warning window, stamped when
  /// the warning arrives. Presentation only; the server owns closure.
  DateTime? soloRoomIdleWarningExpiresAt;
  DateTime? _lastSoloIdleWarningAt;

  void _clearSoloRoomIdleWarning() {
    soloRoomIdleWarning = null;
    soloRoomIdleWarningExpiresAt = null;
  }

  MicroMicInvite? microMicInvite;
  JoinedRoom? joined;
  // Scoped to this account's LiveVoice instance. Never written to disk.
  final _roomElapsed = Stopwatch();
  CompletedRoomSummary? _lastRoomSummary;
  CompletedRoomSummary? get lastRoomSummary => _lastRoomSummary;

  void dismissLastRoomSummary() {
    _lastRoomSummary = null;
    notifyListeners();
  }

  void _finishRoomSummary({required bool completed}) {
    final title = joined?.room.title;
    final elapsed = _roomElapsed.elapsed;
    if (completed &&
        title != null &&
        title.isNotEmpty &&
        elapsed > Duration.zero) {
      _lastRoomSummary = (title: title, elapsed: elapsed);
    }
    _roomElapsed
      ..stop()
      ..reset();
  }

  List<RoomReactionBurst> reactionBursts = [];
  // Reused across retries of the same create payload so an ambiguous
  // response cannot create a second room; cleared on success or edit.
  ({String fingerprint, String clientRequestId})? _pendingCreate;
  String draft = '';
  List<RoomCommentMention> draftMentions = [];
  final List<PendingRoomComment> pendingComments = [];

  void beginPendingComment(PendingRoomComment pending) {
    pendingComments.removeWhere(
      (entry) => entry.clientMessageId == pending.clientMessageId,
    );
    pendingComments.add(pending);
    notifyListeners();
  }

  void settlePendingComment(String clientMessageId, {required bool sent}) {
    final index = pendingComments.indexWhere(
      (entry) => entry.clientMessageId == clientMessageId,
    );
    if (index < 0) return;
    if (sent) {
      pendingComments.removeAt(index);
    } else {
      pendingComments[index].failed = true;
    }
    notifyListeners();
  }

  void dismissPendingComment(String clientMessageId) {
    pendingComments.removeWhere(
      (entry) => entry.clientMessageId == clientMessageId,
    );
    notifyListeners();
  }

  /// Retry a failed comment with its original client message id, so an
  /// ambiguous first attempt cannot duplicate it server-side.
  Future<bool> retryPendingComment(String clientMessageId) async {
    final pending = pendingComments
        .where((entry) => entry.clientMessageId == clientMessageId)
        .firstOrNull;
    if (pending == null || roomId != pending.roomId || busy) return false;
    pending.failed = false;
    notifyListeners();
    final message = pending.message;
    final sent = await perform((id) async {
      try {
        await api.comment(
          id,
          type: message.type,
          content: message.content,
          correctedContent: pending.correctedContent,
          tip: pending.tip,
          replyTo: message.replyTo,
          mentions: message.mentions.isEmpty ? null : message.mentions,
          width: message.width,
          height: message.height,
          clientMessageId: pending.clientMessageId,
        );
      } catch (_) {
        settlePendingComment(clientMessageId, sent: false);
        rethrow;
      }
      settlePendingComment(clientMessageId, sent: true);
    });
    if (!sent &&
        pendingComments.any(
          (entry) => entry.clientMessageId == clientMessageId && !entry.failed,
        )) {
      settlePendingComment(clientMessageId, sent: false);
    }
    return sent;
  }

  RoomMessage? draftReplyTo;
  ({
    String roomId,
    String activityId,
    String? prompt,
    String? turnUserId,
    int? turn,
  })?
  activityDraftKey;
  String activityDraft = '';

  ({
    String roomId,
    String activityId,
    String actorId,
    List<String> statements,
    int? oddIndex,
  })?
  truthsDraft;

  void clearActivityDraft() {
    activityDraftKey = null;
    activityDraft = '';
    truthsDraft = null;
  }

  bool get connected => _media?.connectionState == lk.ConnectionState.connected;
  bool get reconnecting =>
      _media?.connectionState == lk.ConnectionState.reconnecting;
  bool get refreshing => _snapshotRequest != null;
  String? get localRoomUserId => _media?.localParticipant?.identity;

  /// No speculative room title, role or activity content is exported.
  RoomLiveActivityStatus? get roomLiveActivityStatus {
    final current = joined;
    final local = _media?.localParticipant;
    if (roomId == null ||
        current == null ||
        current.room.id != roomId ||
        (!connected && !reconnecting) ||
        local == null) {
      return null;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    int? localDeadline(Object? value) =>
        value is int && value > 0 ? value - _serverClockOffsetMillis : null;
    final microDeadline = local.attributes['seatMode'] == 'MICRO_MIC'
        ? localDeadline(int.tryParse(local.attributes['softExpiresAt'] ?? ''))
        : null;
    final invitation =
        microMicInvite?.expiresAt.millisecondsSinceEpoch ??
        stageInvitationDeadline(local.identity)?.millisecondsSinceEpoch;
    final attention = liveGameAttention(
      current,
      local.identity,
      serverNowMillis: serverNowMillis,
    );
    final pollAttention = livePollAttention(
      current,
      serverNowMillis: serverNowMillis,
    );
    final turn = attention == ActivityAttention.personalTurn;
    final gameDeadline = localDeadline(current.activity?['endsAt']);
    final pollDeadline = localDeadline(current.poll?['endsAt']);
    final gameKind =
        attention != ActivityAttention.idle &&
            (gameDeadline == null || gameDeadline > now)
        ? liveActivityKindForType(current.activity?['type'])
        : null;
    final kind =
        gameKind ??
        (pollAttention == ActivityAttention.respond &&
                (pollDeadline == null || pollDeadline > now)
            ? RoomLiveActivityKind.poll
            : null);
    final response = chooseRoomLiveResponse(
      nowMillis: now,
      game: attention == ActivityAttention.respond && gameKind != null
          ? (
              kind: gameKind,
              deadline: gameDeadline,
              startedAt: localDeadline(current.activity?['startedAt']),
            )
          : null,
      poll: pollAttention == ActivityAttention.respond
          ? (
              kind: RoomLiveActivityKind.poll,
              deadline: pollDeadline,
              startedAt: localDeadline(current.poll?['startedAt']),
            )
          : null,
    );
    final speaker = _confirmedSpeaker(current, _media!);
    return selectRoomLiveActivity(
      fresh: fresh,
      reconnecting: reconnecting,
      listener: current.role == 'LISTENER',
      microphoneOn: micOn,
      nowMillis: now,
      inviteDeadline: invitation,
      microMicDeadline: microDeadline,
      yourTurn: turn,
      turnDeadline: gameDeadline,
      turnStartedAt: localDeadline(current.activity?['startedAt']),
      microMicStartedAt: localDeadline(
        int.tryParse(local.attributes['seatJoinedAt'] ?? ''),
      ),
      roleBadge: current.isHost
          ? 'host'
          : current.canManage
          ? 'moderator'
          : null,
      language: current.room.language,
      participantCount: current.room.count,
      speakerName: speaker?.name,
      speakerAvatar: speaker?.avatarUrl,
      speakerEnergy: _activitySpeakerEnergy,
      activityKind: kind,
      response: response,
      localSpeaker: _activitySpeakerId == local.identity,
    );
  }

  void notifyActivityDeadline() => notifyListeners();

  bool get micOn => _media?.localParticipant?.isMicrophoneEnabled() ?? false;
  bool get canSwitchAudioOutput => _audioOutput.canSwitch;
  bool get speakerOutputPreferred => _audioOutput.speakerPreferred;
  bool get mayPublish {
    final permission = _media?.localParticipant?.permissions;
    return permission != null &&
        permission.canPublish &&
        (permission.canPublishSources.isEmpty ||
            permission.canPublishSources.any(
              (source) => source.name == 'MICROPHONE',
            ));
  }

  @override
  void notifyListeners() {
    if (!_closed) super.notifyListeners();
  }

  Future<bool> setSpeakerOutputPreferred(bool preferred) async {
    if (!canSwitchAudioOutput || audioOutputBusy) return false;
    if (speakerOutputPreferred == preferred) return true;

    return _applySpeakerOutputPreference(preferred);
  }

  Future<bool> _applySpeakerOutputPreference(bool preferred) async {
    audioOutputBusy = true;
    audioOutputError = null;
    notifyListeners();
    try {
      await _audioOutput.setSpeakerPreferred(preferred);
      return true;
    } catch (error) {
      audioOutputError = error;
      return false;
    } finally {
      audioOutputBusy = false;
      notifyListeners();
    }
  }

  Future<void> _requestBluetoothPermission() async {
    bluetoothPermissionBusy = true;
    notifyListeners();
    try {
      bluetoothPermissionState = await _bluetoothPermission.request();
      if (bluetoothPermissionState == RoomBluetoothPermissionState.granted) {
        await _reapplySpeakerOutputPreference();
      }
    } catch (_) {
      bluetoothPermissionState = RoomBluetoothPermissionState.failed;
    } finally {
      bluetoothPermissionBusy = false;
      notifyListeners();
    }
  }

  Future<void> retryBluetoothPermission() async {
    if (busy || bluetoothPermissionBusy) return;
    await _requestBluetoothPermission();
  }

  Future<void> refreshBluetoothPermission() async {
    if (bluetoothPermissionBusy ||
        !{
          RoomBluetoothPermissionState.denied,
          RoomBluetoothPermissionState.permanentlyDenied,
          RoomBluetoothPermissionState.failed,
        }.contains(bluetoothPermissionState)) {
      return;
    }
    try {
      final previous = bluetoothPermissionState;
      bluetoothPermissionState = await _bluetoothPermission.status();
      notifyListeners();
      if (previous != RoomBluetoothPermissionState.granted &&
          bluetoothPermissionState == RoomBluetoothPermissionState.granted) {
        await _reapplySpeakerOutputPreference();
      }
    } catch (_) {
      bluetoothPermissionState = RoomBluetoothPermissionState.failed;
      notifyListeners();
    }
  }

  Future<void> _reapplySpeakerOutputPreference() async {
    if (!connected || !canSwitchAudioOutput || audioOutputBusy) return;
    await _applySpeakerOutputPreference(speakerOutputPreferred);
  }

  Future<void> connect(String id) async {
    if (_closed ||
        busy ||
        (roomId != null && roomId != id) ||
        connected ||
        reconnecting) {
      return;
    }
    final previousRoomId = roomId;
    busy = true;
    error = null;
    unavailableRoom = null;
    if (roomId != id) {
      _clearSoloRoomIdleWarning();
      _resetInvitationClock();
      bluetoothPermissionState = RoomBluetoothPermissionState.notRequested;
    }
    roomId = id;
    fresh = false;
    notifyListeners();
    var joinRequested = false;
    try {
      await _releaseMedia();
      if (_closed) return;
      await _prepareAudio();
      if (_closed) return;
      await _requestBluetoothPermission();
      if (_closed) return;
      joinRequested = true;
      final response = (await api.join(id)).data as Map<String, dynamic>;
      if (_closed) return;
      await _connectMedia(response);
    } catch (e) {
      error = e;
      if (!joinRequested) roomId = previousRoomId;
      if (joinRequested &&
          e is ApiFailure &&
          [401, 403, 404].contains(e.status)) {
        final ended = _isClosedRoom(e);
        unavailableRoom = (roomId: id, ended: ended);
        _finishRoomSummary(completed: ended);
        roomId = null;
        _resetInvitationClock();
        joined = null;
        _clearSoloRoomIdleWarning();
        _pendingMute = false;
        draft = '';
        draftMentions = [];
        draftReplyTo = null;
        pendingComments.clear();
        clearActivityDraft();
      }
      try {
        await _releaseMedia();
      } catch (_) {
        // A failed native teardown keeps the shared audio lease reserved.
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String?> create({
    required String title,
    required String topic,
    required String targetLanguage,
    required String nativeLanguage,
    required int maxStageSeats,
  }) async {
    if (_closed || busy || roomId != null) return null;
    title = title.trim();
    topic = topic.trim();
    if (!validRoomDetails(title, topic)) {
      throw ArgumentError('Invalid room details');
    }
    busy = true;
    error = null;
    _resetInvitationClock();
    notifyListeners();
    final fingerprint =
        '$title\u0000$topic\u0000$targetLanguage\u0000$nativeLanguage\u0000$maxStageSeats';
    if (_pendingCreate?.fingerprint != fingerprint) {
      _pendingCreate = (
        fingerprint: fingerprint,
        clientRequestId: newRoomClientId(),
      );
    }
    try {
      await _prepareAudio();
      if (_closed) return null;
      final result = await api.create(
        title: title,
        topic: topic,
        targetLanguage: targetLanguage,
        nativeLanguage: nativeLanguage,
        maxStageSeats: maxStageSeats,
        clientRequestId: _pendingCreate!.clientRequestId,
      );
      _pendingCreate = null;
      if (_closed) return null;
      final grant = result.data as Map<String, dynamic>;
      roomId = grant['room']['id'] as String;
      await _connectMedia(grant);
    } catch (e) {
      error = e;
      try {
        await _releaseMedia();
      } catch (_) {
        // A failed native teardown keeps the shared audio lease reserved.
      }
      if (roomId == null) rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
    return roomId;
  }

  Future<void> _prepareAudio() async {
    _audioGate?.reserve(this);
    _ownsAudio = true;
    final preparation = _startRoomAudio();
    _preparingAudio = preparation;
    try {
      await preparation;
    } finally {
      _preparingAudio = null;
    }
  }

  Future<void> _startRoomAudio() async {
    await _prepareRoomAudio?.call();
    if (!_closed) await _startPlayback?.call();
  }

  Future<void> _connectMedia(Map<String, dynamic> response) async {
    final uri = Uri.parse(response['mediaUrl'] as String);
    if (uri.scheme != 'wss' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const FormatException('Invalid media endpoint');
    }
    final media = _createMedia();
    _media = media;
    _events = media.createListener()
      ..on<lk.ActiveSpeakersChangedEvent>(
        (_) => _scheduleActivityAudioUpdate(media),
      )
      ..on<lk.TrackMutedEvent>((_) => _scheduleActivityAudioUpdate(media))
      ..on<lk.TrackUnpublishedEvent>((_) => _scheduleActivityAudioUpdate(media))
      ..on<lk.ParticipantDisconnectedEvent>(
        (_) => _scheduleActivityAudioUpdate(media),
      )
      ..on<lk.RoomReconnectingEvent>((_) {
        if (_closed || !identical(media, _media)) return;
        _invalidateSnapshot();
        _roomElapsed.stop();
        fresh = false;
        if (micOn) _restoreMicAfterReconnect = true;
        if (micOn || _unmuteInFlight) unawaited(_stopMicrophone());
        notifyListeners();
      })
      ..on<lk.RoomReconnectedEvent>((_) {
        if (_closed || !identical(media, _media)) return;
        unawaited(_refreshAndRestoreMicrophone(media));
      })
      ..on<lk.RoomDisconnectedEvent>((_) {
        if (_closed || !identical(media, _media)) return;
        _restoreMicAfterReconnect = false;
        _invalidateSnapshot();
        _roomElapsed.stop();
        fresh = false;
        if (micOn || _unmuteInFlight) {
          _micIntent++;
          _pendingMute = true;
        }
        // A terminal disconnect is no longer a playback session. Retain the
        // room ID for explicit reconnect; never leave the notification alive.
        unawaited(
          _releaseMedia().catchError((Object e) {
            error = e;
            notifyListeners();
          }),
        );
        notifyListeners();
      })
      ..on<lk.ParticipantPermissionsUpdatedEvent>((_) {
        if (_closed || !identical(media, _media)) return;
        if (!mayPublish) {
          _restoreMicAfterReconnect = false;
          if (micOn || _unmuteInFlight) unawaited(microphone(false));
        }
        _scheduleRefresh();
      })
      ..on<lk.ParticipantAttributesChanged>((_) {
        if (_closed || !identical(media, _media)) return;
        _refreshSeatCountdown();
        notifyListeners();
      })
      ..on<lk.ParticipantConnectionQualityUpdatedEvent>((event) {
        if (_closed ||
            !identical(media, _media) ||
            event.participant.identity != media.localParticipant?.identity) {
          return;
        }
        final nextMode = switch (event.connectionQuality) {
          lk.ConnectionQuality.poor ||
          lk.ConnectionQuality.lost => 'LOW_BANDWIDTH',
          lk.ConnectionQuality.good ||
          lk.ConnectionQuality.excellent => 'OPTIMAL',
          lk.ConnectionQuality.unknown => null,
        };
        if (nextMode != null) _queueNetworkMode(nextMode);
      })
      ..on<lk.DataReceivedEvent>((event) {
        if (_closed ||
            !identical(media, _media) ||
            event.participantIdentity.isNotEmpty) {
          return;
        }
        if (event.topic == 'room-events') {
          _handleRoomEvent(event.data);
        } else if (event.topic == 'room-chat') {
          _scheduleRefresh();
        }
      });
    final connecting = media.connect(
      uri.toString(),
      response['mediaToken'] as String,
    );
    _connectingMedia = connecting;
    try {
      await connecting;
    } finally {
      _connectingMedia = null;
    }
    if (!_closed && media == _media) await refresh();
  }

  void _handleRoomEvent(List<int> data) {
    Object? payload;
    try {
      payload = jsonDecode(utf8.decode(data));
    } on FormatException {
      _scheduleRefresh();
      return;
    }
    if (payload is! Map<String, dynamic>) {
      _scheduleRefresh();
      return;
    }
    if (payload['roomId'] != roomId) return;

    switch (payload['type']) {
      case 'MIC_INVITE':
        _handleMicroMicInvite(payload);
        return;
      case 'ROOM_IDLE_WARNING':
        _handleRoomIdleWarning(payload);
        return;
      case 'PRESENCE_CHANGED':
      case 'PARTICIPANT_PROFILE_UPDATED':
        // Membership can change outside the preview without changing its size.
        _audienceRevision++;
        _scheduleRefresh();
        return;
      case 'HAND_RAISED':
        _handleStageHandRaise(payload);
        _scheduleRefresh();
        return;
      case 'REACTIONS':
        _handleRoomReactions(payload);
        return;
      default:
        _scheduleRefresh();
        return;
    }
  }

  void _handleStageHandRaise(Map<String, dynamic> event) {
    final feedback = _onStageHandRaised;
    final hostId = _media?.localParticipant?.identity;
    final current = joined;
    final target = event['targetUserId'];
    final stage = event['stage'];
    final queue = stage is Map ? stage['handRaiseQueue'] : null;
    final wireTime = event['timestamp'];
    final timestamp = wireTime is String ? DateTime.tryParse(wireTime) : null;
    final lastEvent = _lastHandRaiseEvent;
    if (feedback == null ||
        !connected ||
        !fresh ||
        current?.role != 'HOST' ||
        hostId == null ||
        current?.hostId != hostId ||
        target is! String ||
        target.isEmpty ||
        target == hostId ||
        queue is! List ||
        !queue.contains(target) ||
        timestamp == null ||
        lastEvent != null && !timestamp.isAfter(lastEvent)) {
      return;
    }
    _lastHandRaiseEvent = timestamp;
    // One subdued cue for a burst. Nothing is queued or replayed later.
    if (_handRaiseCueCooldown.isRunning &&
        _handRaiseCueCooldown.elapsed < const Duration(seconds: 2)) {
      return;
    }
    _handRaiseCueCooldown
      ..reset()
      ..start();
    feedback();
  }

  void _handleMicroMicInvite(
    Map<String, dynamic> event, {
    bool fromSnapshot = false,
  }) {
    final targetUserId = event['targetUserId'];
    final localId = _media?.localParticipant?.identity;
    final engagement = event['engagement'];
    final invitePayload = engagement is Map<String, dynamic>
        ? engagement['invite']
        : null;
    if (_closed ||
        localId == null ||
        localId.isEmpty ||
        targetUserId != localId ||
        (joined != null && joined!.role != 'LISTENER') ||
        invitePayload is! Map<String, dynamic>) {
      return;
    }

    final inviteId = invitePayload['id'];
    final inviterId = invitePayload['inviterId'];
    final expiryValue = invitePayload['expiresAt'];
    // Engagement.Invite.expiresAt is epoch milliseconds on the current
    // service. Older deployments/fixtures can still emit an ISO instant.
    final expiry = switch (expiryValue) {
      final int millis => millis,
      final String iso => DateTime.tryParse(iso)?.millisecondsSinceEpoch,
      _ => null,
    };
    if (inviteId is! String ||
        inviteId.isEmpty ||
        inviterId is! String ||
        inviterId.isEmpty ||
        expiry == null ||
        expiry <= 0 ||
        expiry > 8640000000000000 ||
        inviteId == _lastMicroInviteId ||
        (_lastMicroInviteServerExpiry != null &&
            expiry <= _lastMicroInviteServerExpiry!)) {
      return;
    }
    final eventClock = (engagement as Map<String, dynamic>)['serverNow'];
    if (!fromSnapshot &&
        eventClock is int &&
        _microInviteSnapshotServerNow != null &&
        eventClock < _microInviteSnapshotServerNow!) {
      return;
    }
    if (!_hasServerClock &&
        eventClock is int &&
        eventClock > 0 &&
        eventClock <= 8640000000000000) {
      _setServerClock(eventClock);
    }
    final remainingMillis = expiry - serverNowMillis;
    // Current invites last 60 seconds; allow a small clock/transport margin.
    if (remainingMillis <= 0 || remainingMillis > 65000) return;
    final localDeadline = DateTime.now().add(
      Duration(milliseconds: remainingMillis),
    );

    final note = invitePayload['note'];
    _lastMicroInviteId = inviteId;
    _lastMicroInviteServerExpiry = expiry;
    if (!fromSnapshot) _microInviteEventGeneration++;
    _setMicroMicInvite(
      MicroMicInvite(
        id: inviteId,
        inviterId: inviterId,
        expiresAt: localDeadline,
        serverExpiresAtMillis: expiry,
        note: note is String && note.trim().isNotEmpty ? note.trim() : null,
      ),
    );
    notifyListeners();
  }

  void _setMicroMicInvite(MicroMicInvite invite) {
    _microMicInviteExpiry?.cancel();
    final remaining = invite.expiresAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _clearMicroMicInvite();
      return;
    }
    microMicInvite = invite;
    _microMicInviteExpiry = Timer(remaining, () {
      if (microMicInvite?.id != invite.id) return;
      _clearMicroMicInvite();
      notifyListeners();
    });
  }

  void _setServerClock(int millis) {
    _serverClockOffsetMillis = millis - DateTime.now().millisecondsSinceEpoch;
    _hasServerClock = true;
    final invite = microMicInvite;
    final expiry = invite?.serverExpiresAtMillis;
    if (invite != null && expiry != null) {
      final remainingMillis = expiry - serverNowMillis;
      if (remainingMillis <= 0) {
        _clearMicroMicInvite();
        return;
      }
      if (remainingMillis > 65000) return;
      final deadline = DateTime.now().add(
        Duration(milliseconds: remainingMillis),
      );
      if (deadline.difference(invite.expiresAt).abs() >=
          const Duration(seconds: 1)) {
        _setMicroMicInvite(
          MicroMicInvite(
            id: invite.id,
            inviterId: invite.inviterId,
            expiresAt: deadline,
            serverExpiresAtMillis: expiry,
            note: invite.note,
          ),
        );
      }
    }
  }

  void _resetInvitationClock() {
    _lastSoloIdleWarningAt = null;
    _clearMicroMicInvite();
    _stageInviteExpiry?.cancel();
    _stageInviteExpiry = null;
    _lastMicroInviteId = null;
    _microInviteSnapshotServerNow = null;
    _lastMicroInviteServerExpiry = null;
    _serverClockOffsetMillis = 0;
    _hasServerClock = false;
  }

  void _handleRoomIdleWarning(Map<String, dynamic> event) {
    final targetUserId = event['targetUserId'];
    final extension = event['idleExtensionMinutes'];
    if (targetUserId is! String ||
        targetUserId.isEmpty ||
        targetUserId != localRoomUserId ||
        (extension != null && (extension is! int || extension < 0))) {
      return;
    }
    final wireTime = event['timestamp'];
    final timestamp = wireTime is String ? DateTime.tryParse(wireTime) : null;
    final previous = _lastSoloIdleWarningAt;
    if (timestamp != null && previous != null && !timestamp.isAfter(previous)) {
      return;
    }
    if (timestamp != null) _lastSoloIdleWarningAt = timestamp;
    final warning = (
      targetUserId: targetUserId,
      extensionMinutes: extension as int?,
    );
    // A repeated warning with a newer timestamp is a new 60s window.
    soloRoomIdleWarning = warning;
    soloRoomIdleWarningExpiresAt = DateTime.now().add(
      const Duration(seconds: 60),
    );
    notifyListeners();
  }

  void _handleRoomReactions(Map<String, dynamic> event) {
    final reactions = event['reactions'];
    if (reactions is! List) return;

    final newBursts = <RoomReactionBurst>[];
    for (final item in reactions) {
      if (item is! Map<String, dynamic>) continue;
      final userId = item['userId'];
      final reaction = item['reaction'];
      if (userId is! String || reaction is! String) continue;
      final emoji = _roomReactionEmojis[reaction];
      if (emoji == null) continue;
      newBursts.add(
        RoomReactionBurst(_nextReactionId++, userId, reaction, emoji),
      );
    }
    if (newBursts.isEmpty) return;

    final combined = [...reactionBursts, ...newBursts];
    reactionBursts = combined.length > 24
        ? combined.sublist(combined.length - 24)
        : combined;
    _reactionExpiry?.cancel();
    _reactionExpiry = Timer(const Duration(milliseconds: 2800), () {
      reactionBursts = [];
      notifyListeners();
    });
    notifyListeners();
  }

  void _scheduleRefresh([Duration delay = const Duration(milliseconds: 180)]) {
    if (_closed || !connected || _timer?.isActive == true) return;
    _timer = Timer(delay, refresh);
  }

  // A read started before the media connection changed cannot authorize the
  // new session. Release its waiters and let the new epoch fetch immediately.
  // The HTTP completion is still safely ignored if it arrives later.
  void _invalidateSnapshot() {
    _snapshotEpoch++;
    _snapshotFailures = 0;
    _timer?.cancel();
    _timer = null;
    _refreshAgain = false;
    final previous = _snapshotRequest;
    _snapshotRequest = null;
    if (previous != null && !previous.isCompleted) previous.complete();
  }

  void _retrySnapshot(Object failure) {
    final delay = transientReadRetryDelay(_snapshotFailures++, failure);
    if (delay != null) _scheduleRefresh(delay);
  }

  /// Wait for a snapshot that started after the caller's request. Ordinary
  /// realtime refreshes stay debounced, while mutations need a confirmed read.
  Future<void> refreshAfterCurrent() async {
    final id = roomId;
    if (_closed || id == null || !connected) return;
    final previous = _snapshotInFlight;
    if (previous != null) {
      await previous;
      if (_closed || roomId != id || !connected) return;
      final newer = _snapshotInFlight;
      if (newer != null) {
        await newer;
        return;
      }
    }
    await refresh();
  }

  Future<void> refresh() async {
    final id = roomId, media = _media;
    if (_closed || id == null || !connected) return;
    if (_snapshotRequest != null) {
      _refreshAgain = true;
      return;
    }
    _timer?.cancel();
    final completion = Completer<void>();
    _snapshotRequest = completion;
    final epoch = _snapshotEpoch;
    final inviteGeneration = _microInviteEventGeneration;
    bool isCurrent() =>
        !_closed &&
        roomId == id &&
        media == _media &&
        connected &&
        epoch == _snapshotEpoch;
    // Only recovery is visible; routine snapshot updates should stay quiet.
    if (!fresh) notifyListeners();
    try {
      final result = JoinedRoom.fromJson(
        (await api.snapshot(id)).data as Map<String, dynamic>,
      );
      if (!isCurrent()) return;
      if (result.room.id != id) {
        throw const FormatException('Room snapshot ID mismatch');
      }
      joined = result;
      _roomElapsed.start();
      if (activityDraftKey != null &&
          activityDraftKey != result.activityDraftKey) {
        clearActivityDraft();
      }
      if (truthsDraft case final pending?
          when pending.roomId != result.room.id ||
              pending.activityId != result.activity?['id'] ||
              result.activity?['statements'] != null) {
        truthsDraft = null;
      }
      final engagement = result.snapshot['engagement'];
      final serverNow = engagement is Map ? engagement['serverNow'] : null;
      if (serverNow is int && serverNow > 0 && serverNow <= 8640000000000000) {
        _setServerClock(serverNow);
      }
      _refreshSeatCountdown();
      _scheduleStageInviteExpiry();
      if (result.role != 'LISTENER') {
        _clearMicroMicInvite();
      } else if (engagement is Map &&
          engagement.containsKey('microMicInvite') &&
          inviteGeneration == _microInviteEventGeneration) {
        // Old servers omit the field. A new server's explicit null means
        // there is no outstanding pass. Never erase a newer realtime invite
        // received while this snapshot was in flight.
        final pending = engagement['microMicInvite'];
        if (serverNow is int && serverNow > 0) {
          _microInviteSnapshotServerNow = serverNow;
        }
        if (pending == null) {
          _clearMicroMicInvite();
        } else if (pending is Map<String, dynamic>) {
          _handleMicroMicInvite({
            'targetUserId': media?.localParticipant?.identity,
            'engagement': {'invite': pending, 'serverNow': serverNow},
          }, fromSnapshot: true);
        }
      }
      // Participant count can lag the warning; only losing the host role
      // clears it. The server decides whether an extension is granted.
      if (result.role != 'HOST') {
        _clearSoloRoomIdleWarning();
      }
      fresh = true;
      _refreshEngagementDeadlines();
      _refreshActivityPacing();
      error = null;
      final participant = media?.localParticipant;
      if (participant != null &&
          (micOn || _unmuteInFlight) &&
          (result.role == 'LISTENER' ||
              result.hostMuted(participant.identity) ||
              !mayPublish)) {
        await _stopMicrophone();
      }
      if (!isCurrent()) return;
      if (result.role == 'LISTENER') _pendingMute = false;
      if (_pendingMute) {
        try {
          await api.selfMute(id, true);
          if (!isCurrent()) return;
          _pendingMute = false;
        } catch (e) {
          if (!isCurrent()) return;
          fresh = false;
          error = e;
          _retrySnapshot(e);
        }
      }
      if (fresh) _snapshotFailures = 0;
    } catch (e) {
      if (!isCurrent()) return;
      fresh = false;
      error = e;
      // Keep listening on a transient outage, but never publish while the
      // server can no longer confirm stage permissions.
      if (micOn || _unmuteInFlight) await _stopMicrophone();
      if (_closed || roomId != id || (_media != null && !isCurrent())) {
        return;
      }
      if (_isPresencePending(e) && _snapshotFailures < 6) {
        // Create/join never registers presence server-side; only the
        // LiveKit participant_joined webhook does. The first snapshot
        // after media connects can race that webhook and read 403
        // not-in-room for a room the user just created. Keep the media
        // session and retry until presence lands instead of declaring
        // the room unavailable and tearing the session down.
        _scheduleRefresh(Duration(seconds: 1 << _snapshotFailures++));
      } else if (e is ApiFailure && [401, 403, 404].contains(e.status)) {
        try {
          await _releaseMedia();
        } catch (_) {
          // Uncertain native teardown retains the audio lease. Still remove
          // the revoked room from the app rather than exposing stale state.
        }
        if (_closed || roomId != id || _media != null) return;
        final ended = _isClosedRoom(e);
        unavailableRoom = (roomId: id, ended: ended);
        _finishRoomSummary(completed: ended);
        roomId = null;
        _resetInvitationClock();
        joined = null;
        _clearSoloRoomIdleWarning();
        _pendingMute = false;
        draft = '';
        draftMentions = [];
        draftReplyTo = null;
        pendingComments.clear();
        clearActivityDraft();
        notifyListeners();
      } else if (isCurrent()) {
        _retrySnapshot(e);
      }
    } finally {
      if (identical(_snapshotRequest, completion)) {
        _snapshotRequest = null;
        notifyListeners();
        if (_refreshAgain) {
          _refreshAgain = false;
          _scheduleRefresh();
        }
      }
      if (!completion.isCompleted) completion.complete();
    }
  }

  Future<bool> sendReaction(String reaction) {
    if (!_roomReactionEmojis.containsKey(reaction)) return Future.value(false);
    return perform((id) => api.reactToRoom(id, reaction));
  }

  Future<bool> keepSoloRoomAlive(String hostId) async {
    final id = roomId;
    final warning = soloRoomIdleWarning;
    final warningAt = _lastSoloIdleWarningAt;
    if (_closed ||
        busy ||
        id == null ||
        !connected ||
        !fresh ||
        joined?.role != 'HOST' ||
        warning == null ||
        warning.targetUserId != hostId ||
        warning.extensionMinutes == 0) {
      return false;
    }
    final acknowledged = await perform(api.keepalive);
    // New servers return 204 even when no extension was granted. Do not
    // manufacture a lease or clear a newer warning based on that response.
    if (acknowledged &&
        roomId == id &&
        soloRoomIdleWarning == warning &&
        _lastSoloIdleWarningAt == warningAt) {
      _clearSoloRoomIdleWarning();
      notifyListeners();
    }
    return acknowledged;
  }

  bool canRespondToMicroMicInvite(bool accept, {String? expectedInviteId}) {
    final id = roomId, invite = microMicInvite, current = joined;
    return !_closed &&
        !busy &&
        id != null &&
        connected &&
        fresh &&
        current != null &&
        current.room.id == id &&
        current.role == 'LISTENER' &&
        (!accept || current.hasSeat) &&
        invite != null &&
        (expectedInviteId == null || invite.id == expectedInviteId) &&
        invite.expiresAt.isAfter(DateTime.now());
  }

  Future<bool> respondToMicroMicInvite(
    bool accept, {
    String? expectedInviteId,
  }) async {
    if (!canRespondToMicroMicInvite(
      accept,
      expectedInviteId: expectedInviteId,
    )) {
      return false;
    }
    final invite = microMicInvite!;
    final invitedRoom = roomId;
    final accepted = await perform(
      (roomId) => api.respondToMicroMicInvite(roomId, invite.id, accept),
    );
    final confirmedSeat =
        accept &&
        !accepted &&
        roomId == invitedRoom &&
        fresh &&
        joined?.role == 'SPEAKER';
    if (confirmedSeat) {
      error = null;
      notifyListeners();
    }
    if (accepted && microMicInvite?.id == invite.id) {
      _clearMicroMicInvite();
      notifyListeners();
    } else if (microMicInvite?.id == invite.id &&
        error is ApiFailure &&
        (error as ApiFailure).status == 404) {
      _clearMicroMicInvite();
      notifyListeners();
    }
    return accepted || confirmedSeat;
  }

  void _queueNetworkMode(String mode) {
    if (_closed || mode == _pendingNetworkMode) return;
    if (mode == _reportedNetworkMode && !_sendingNetworkMode) {
      _pendingNetworkMode = null;
      _networkModeTimer?.cancel();
      _networkModeTimer = null;
      return;
    }
    _pendingNetworkMode = mode;
    _scheduleNetworkMode();
  }

  void _scheduleNetworkMode() {
    final mode = _pendingNetworkMode;
    if (_closed || _sendingNetworkMode || mode == null) return;
    if (mode == _reportedNetworkMode) {
      _pendingNetworkMode = null;
      return;
    }
    final lastAttempt = _lastNetworkModeAttempt;
    final remaining = lastAttempt == null
        ? Duration.zero
        : const Duration(seconds: 3) - DateTime.now().difference(lastAttempt);
    if (remaining > Duration.zero) {
      _networkModeTimer ??= Timer(remaining, () {
        _networkModeTimer = null;
        unawaited(_sendNetworkMode());
      });
      return;
    }
    unawaited(_sendNetworkMode());
  }

  Future<void> _sendNetworkMode() async {
    final id = roomId, media = _media, mode = _pendingNetworkMode;
    if (_closed || mode == null || id == null || media == null || !connected) {
      _pendingNetworkMode = null;
      return;
    }
    var primaryTrackSids = <String>[];
    var secondaryTrackSids = <String>[];
    if (mode == 'LOW_BANDWIDTH') {
      final activeSpeakerIds = media.activeSpeakers
          .map((participant) => participant.identity)
          .toSet();
      for (final participant in media.remoteParticipants.values) {
        for (final publication in participant.audioTrackPublications) {
          if (publication.source != lk.TrackSource.microphone) continue;
          if (activeSpeakerIds.contains(participant.identity) ||
              primaryTrackSids.length < 2) {
            primaryTrackSids.add(publication.sid);
          } else {
            secondaryTrackSids.add(publication.sid);
          }
        }
      }
      primaryTrackSids = primaryTrackSids.take(20).toList();
      secondaryTrackSids = secondaryTrackSids.take(20).toList();
      if (secondaryTrackSids.isEmpty) {
        _pendingNetworkMode = null;
        return;
      }
    }
    _pendingNetworkMode = null;
    _sendingNetworkMode = true;
    _lastNetworkModeAttempt = DateTime.now();
    try {
      await api.updateNetworkMode(
        id,
        mode: mode,
        secondaryTrackSidsToDrop: secondaryTrackSids,
        primaryTrackSidsToKeep: primaryTrackSids,
      );
      if (roomId == id && _media == media) _reportedNetworkMode = mode;
    } catch (_) {
    } finally {
      if (roomId == id && _media == media) {
        _sendingNetworkMode = false;
        if (_pendingNetworkMode == _reportedNetworkMode) {
          _pendingNetworkMode = null;
        }
        _scheduleNetworkMode();
      }
    }
  }

  bool isMicroMicSeat(String userId) {
    final participant = _participant(userId);
    return participant?.attributes['seatMode'] == 'MICRO_MIC';
  }

  Listenable? participantListenable(String userId) => _participant(userId);

  bool? participantIsSpeaking(String userId) =>
      _participant(userId)?.isSpeaking;

  bool? participantIsMuted(String userId) => _participant(userId)?.isMuted;

  /// Host opt-in for timed Hot Seat/Word Clue rounds. Quiz and poll deadlines
  /// already run on the server, so the client never schedules their mutations.
  bool get activityPacingEnabled =>
      _pacedActivity == (roomId, joined?.activity?['id']);

  bool get canPaceActivity {
    final room = joined;
    final activity = room?.activity;
    return room?.isHost == true &&
        activity?['id'] is String &&
        activity?['endsAt'] is int &&
        ((activity?['type'] == 'HOT_SEAT' && activity?['turn'] is int) ||
            (activity?['type'] == 'WORD_CHALLENGE' &&
                activity?['answerText'] == null));
  }

  void setActivityPacing(bool enabled) {
    if (!enabled) {
      _clearActivityPacing();
    } else {
      if (!canPaceActivity || !connected || !fresh || busy || roomId == null) {
        return;
      }
      _pacedActivity = (roomId!, joined!.activity!['id'] as String);
      _refreshActivityPacing();
    }
    notifyListeners();
  }

  void _clearActivityPacing() {
    _activityPacingTimer?.cancel();
    _activityPacingTimer = null;
    _pacedActivity = null;
    _attemptedDeadline = null;
  }

  void _refreshActivityPacing() {
    _activityPacingTimer?.cancel();
    _activityPacingTimer = null;
    if (_pacedActivity == null) return;
    if (!activityPacingEnabled || !canPaceActivity || !connected || !fresh) {
      _clearActivityPacing();
      return;
    }
    final activity = joined!.activity!;
    final id = activity['id'] as String;
    final deadline = activity['endsAt'] as int;
    final turn = activity['turn'];
    final wait = deadline - serverNowMillis;
    // Never catch up an expired timer when returning from a stale snapshot.
    if (wait <= 0 || _attemptedDeadline == (id, deadline)) {
      _clearActivityPacing();
      return;
    }
    _activityPacingTimer = Timer(Duration(milliseconds: wait), () async {
      final current = joined?.activity;
      if (_closed ||
          !activityPacingEnabled ||
          !canPaceActivity ||
          !connected ||
          !fresh ||
          busy ||
          current?['endsAt'] != deadline ||
          current?['turn'] != turn ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          serverNowMillis < deadline) {
        _clearActivityPacing();
        if (!_closed) notifyListeners();
        return;
      }
      _attemptedDeadline = (id, deadline);
      final engagement = EngagementApi(api.http);
      final success = await perform((room) async {
        if (current?['type'] == 'HOT_SEAT') {
          await engagement.nextTurn(room, id, expectedTurn: turn as int);
        } else {
          await engagement.reveal(room, id);
        }
      });
      if (_closed) return;
      if (!success) _clearActivityPacing();
      notifyListeners();
    });
  }

  List<(String, String, int)> _pendingEngagementDeadlines() {
    final poll = joined?.poll, game = joined?.activity;
    final deadlines = <(String, String, int)>[];
    final pollId = poll?['id'], pollEnd = poll?['endsAt'];
    if (poll?['status'] == 'OPEN' &&
        pollId is String &&
        pollEnd is int &&
        pollEnd > 0) {
      deadlines.add((pollId, 'poll', pollEnd));
    }
    final quizId = game?['id'];
    if (game?['type'] == 'QUIZ_ROUND' && quizId is String) {
      final revealed = game?['answerIndex'] != null;
      final end = game?[revealed ? 'quizReviewEndsAt' : 'endsAt'];
      if (end is int && end > 0) {
        deadlines.add((quizId, revealed ? 'quiz-review' : 'quiz', end));
      }
    }
    return deadlines;
  }

  void _refreshEngagementDeadlines() {
    _engagementDeadlineTimer?.cancel();
    _engagementDeadlineTimer = null;
    if (_closed || !connected || !fresh || roomId == null) return;
    final deadlines = _pendingEngagementDeadlines();
    _deadlineReads.removeWhere((key, _) => !deadlines.contains(key));
    final now = serverNowMillis;
    int? wait;
    for (final key in deadlines) {
      final attempts = _deadlineReads[key] ?? 0;
      if (attempts >= 2) continue;
      final remaining = key.$3 - now;
      final delay = remaining > 0
          ? remaining
          : attempts == 0
          ? 0
          : 1000;
      if (wait == null || delay < wait) wait = delay;
    }
    if (wait == null) return;
    final expectedRoom = roomId;
    _engagementDeadlineTimer = Timer(Duration(milliseconds: wait), () {
      _engagementDeadlineTimer = null;
      if (_closed || !connected || !fresh || roomId != expectedRoom) return;
      final due = _pendingEngagementDeadlines()
          .where(
            (key) =>
                key.$3 <= serverNowMillis && (_deadlineReads[key] ?? 0) < 2,
          )
          .toList();
      if (due.isEmpty) {
        _refreshEngagementDeadlines();
        return;
      }
      for (final key in due) {
        _deadlineReads[key] = (_deadlineReads[key] ?? 0) + 1;
      }
      // Disable elapsed answer actions immediately. The read-only fallback
      // recovers missed server timer events; never reveal/advance locally.
      notifyListeners();
      _scheduleRefresh();
    });
  }

  int get serverNowMillis =>
      DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMillis;

  int? microMicSecondsRemaining(String userId) {
    final participant = _participant(userId);
    if (participant?.attributes['seatMode'] != 'MICRO_MIC') return null;
    final expiry = int.tryParse(participant?.attributes['softExpiresAt'] ?? '');
    if (expiry == null || expiry <= 0) return null;
    final now =
        DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMillis;
    return ((expiry - now) / 1000).ceil().clamp(0, 3600);
  }

  lk.Participant? _participant(String userId) {
    final media = _media;
    if (media == null) return null;
    final local = media.localParticipant;
    if (local?.identity == userId) return local;
    for (final remote in media.remoteParticipants.values) {
      if (remote.identity == userId) return remote;
    }
    return null;
  }

  void _refreshSeatCountdown() {
    final participants = _currentParticipants;
    final hasLiveCountdown = participants.any((participant) {
      final expiresAt = int.tryParse(
        participant.attributes['softExpiresAt'] ?? '',
      );
      return participant.attributes['seatMode'] == 'MICRO_MIC' &&
          expiresAt != null &&
          expiresAt >
              DateTime.now().millisecondsSinceEpoch + _serverClockOffsetMillis;
    });
    if (!hasLiveCountdown) {
      _seatCountdown?.cancel();
      _seatCountdown = null;
      return;
    }
    _seatCountdown ??= Timer.periodic(const Duration(seconds: 1), (_) {
      final hasTimeLeft = _currentParticipants.any(
        (participant) =>
            (microMicSecondsRemaining(participant.identity) ?? 0) > 0,
      );
      if (!hasTimeLeft) {
        _seatCountdown?.cancel();
        _seatCountdown = null;
      }
      notifyListeners();
    });
  }

  List<lk.Participant> get _currentParticipants => [
    ?_media?.localParticipant,
    ...?_media?.remoteParticipants.values,
  ];

  Future<bool> extendMicroMic(String targetUserId) async {
    final id = roomId,
        current = joined,
        localId = _media?.localParticipant?.identity;
    final mayManageAnother = current?.canManage == true;
    if (_closed ||
        busy ||
        id == null ||
        !connected ||
        !fresh ||
        current == null ||
        (!mayManageAnother && targetUserId != localId) ||
        !current.speakers.any((speaker) => speaker.id == targetUserId) ||
        !isMicroMicSeat(targetUserId)) {
      return false;
    }
    return perform((id) => api.extendMicroMic(id, targetUserId));
  }

  void _clearMicroMicInvite() {
    _microMicInviteExpiry?.cancel();
    _microMicInviteExpiry = null;
    microMicInvite = null;
  }

  DateTime? stageInvitationDeadline(String userId) => joined
      ?.stageInviteExpiryFor(userId)
      ?.subtract(Duration(milliseconds: _serverClockOffsetMillis));

  void _scheduleStageInviteExpiry() {
    _stageInviteExpiry?.cancel();
    _stageInviteExpiry = null;
    final userId = _media?.localParticipant?.identity;
    final deadline = userId == null ? null : stageInvitationDeadline(userId);
    if (deadline == null || joined?.role != 'LISTENER') return;
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    _stageInviteExpiry = Timer(remaining, () {
      _stageInviteExpiry = null;
      notifyListeners();
      _scheduleRefresh(Duration.zero);
    });
  }

  bool _canRespondToStageInvite(
    String expectedRoomId,
    String userId,
    StageInviteIdentity identity, {
    required bool accept,
  }) {
    final current = joined;
    final localId = _media?.localParticipant?.identity;
    return !_closed &&
        !busy &&
        fresh &&
        connected &&
        roomId == expectedRoomId &&
        current != null &&
        current.room.id == expectedRoomId &&
        current.role == 'LISTENER' &&
        (localId == null || localId == userId) &&
        current.stageInviteIdentityFor(userId) == identity &&
        (identity.inviteId == null || identity.expiresAt != null) &&
        stageInvitationDeadline(userId)?.isAfter(DateTime.now()) != false &&
        !current.speakers.any((speaker) => speaker.id == userId) &&
        (!accept || (current.hasSeat && !micOn && !_unmuteInFlight));
  }

  Future<bool> acceptStageInvitation(
    String expectedRoomId,
    String userId, {
    StageInviteIdentity? expectedInvite,
  }) => _respondToStageInvite(
    expectedRoomId,
    userId,
    expectedInvite: expectedInvite,
    accept: true,
  );

  Future<bool> declineStageInvitation(
    String expectedRoomId,
    String userId, {
    StageInviteIdentity? expectedInvite,
  }) => _respondToStageInvite(
    expectedRoomId,
    userId,
    expectedInvite: expectedInvite,
    accept: false,
  );

  Future<bool> _respondToStageInvite(
    String expectedRoomId,
    String userId, {
    required StageInviteIdentity? expectedInvite,
    required bool accept,
  }) async {
    final identity = expectedInvite ?? joined?.stageInviteIdentityFor(userId);
    if (identity == null ||
        !_canRespondToStageInvite(
          expectedRoomId,
          userId,
          identity,
          accept: accept,
        )) {
      return false;
    }
    // These two backend routes accept the current invitation, not an invite ID.
    // Check the actual server identity immediately before sending. The backend
    // remains responsible for atomic validation inside the mutation.
    await refreshAfterCurrent();
    if (!_canRespondToStageInvite(
      expectedRoomId,
      userId,
      identity,
      accept: accept,
    )) {
      return false;
    }
    final responded = await perform(
      accept ? api.acceptInvite : api.declineInvite,
    );
    if (responded) return true;
    final current = joined;
    final confirmed =
        roomId == expectedRoomId &&
        fresh &&
        current != null &&
        (accept
            ? current.role == 'SPEAKER' &&
                  current.speakers.any((speaker) => speaker.id == userId)
            : current.role == 'LISTENER' && !current.invited(userId));
    if (confirmed) {
      error = null;
      notifyListeners();
    }
    // The acceptance route seats the user muted; never enable local capture.
    return confirmed;
  }

  bool canRespondToRaisedHand(
    String expectedRoomId,
    String targetUserId, {
    required bool approve,
  }) {
    final current = joined;
    return !_closed &&
        roomId == expectedRoomId &&
        current != null &&
        current.room.id == expectedRoomId &&
        connected &&
        fresh &&
        !busy &&
        current.canManage &&
        current.raised(targetUserId) &&
        (!approve || current.hasSeat) &&
        !current.speakers.any((speaker) => speaker.id == targetUserId);
  }

  Future<bool> respondToRaisedHand(
    String expectedRoomId,
    String targetUserId, {
    required bool approve,
  }) {
    if (!canRespondToRaisedHand(
      expectedRoomId,
      targetUserId,
      approve: approve,
    )) {
      return Future.value(false);
    }
    return perform(
      (id) => approve
          ? api.approve(id, targetUserId)
          : api.lowerHand(id, targetUserId),
    );
  }

  Future<bool> perform(Future<void> Function(String) action) async {
    final id = roomId;
    if (_closed || busy || id == null || !connected || !fresh) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action(id);
      if (_closed || roomId != id) return false;
      await refreshAfterCurrent();
      return !_closed && roomId == id;
    } catch (e) {
      if (!_closed && roomId == id) {
        await refreshAfterCurrent();
        if (!_closed && roomId == id) error = e;
      }
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _refreshAndRestoreMicrophone(lk.Room media) async {
    await refresh();
    if (!_restoreMicAfterReconnect) return;
    _restoreMicAfterReconnect = false;
    final participant = media.localParticipant;
    if (_closed ||
        !identical(media, _media) ||
        !connected ||
        !fresh ||
        busy ||
        micOn ||
        _unmuteInFlight ||
        _pendingMute ||
        participant == null ||
        !mayPublish ||
        joined == null ||
        joined!.role == 'LISTENER' ||
        joined!.hostMuted(participant.identity)) {
      return;
    }
    // microphone(true) re-checks publish permission and surfaces a denied
    // OS permission instead of silently publishing.
    await microphone(true);
  }

  Future<void> _stopMicrophone() async {
    _micIntent++;
    _pendingMute = true;
    try {
      await _media?.localParticipant?.setMicrophoneEnabled(false);
    } catch (e) {
      // Disconnect if the native audio track cannot be muted.
      try {
        await _releaseMedia();
      } catch (_) {
        // An uncertain teardown retains the shared lease.
      }
      fresh = false;
      error = e;
    }
    notifyListeners();
  }

  Future<void> suspendMicrophone() async {
    if (_closed || (!micOn && !_unmuteInFlight)) return;
    await microphone(false);
  }

  Future<void> microphone(bool enable) async {
    if (!enable) {
      _restoreMicAfterReconnect = false;
      await _stopMicrophone();
      await refresh();
      return;
    }
    await perform((id) async {
      final media = _media;
      final participant = media?.localParticipant;
      final intent = ++_micIntent;
      bool permitted() =>
          !_closed &&
          connected &&
          fresh &&
          media == _media &&
          intent == _micIntent &&
          mayPublish &&
          joined != null &&
          joined!.role != 'LISTENER' &&
          !joined!.hostMuted(participant!.identity);
      if (participant == null || !permitted() || _pendingMute) {
        throw const ApiFailure(403);
      }
      _unmuteInFlight = true;
      try {
        await api.selfMute(id, false);
        if (!permitted()) throw const ApiFailure(403);
        final track = await participant.setMicrophoneEnabled(true);
        if (!permitted()) throw const ApiFailure(403);
        if (track == null || !micOn) throw MicrophoneFailure.unavailable;
      } catch (e) {
        if (media == _media && !_closed) await _stopMicrophone();
        if (e.toString().contains('NotAllowedError')) {
          throw MicrophoneFailure.permissionDenied;
        }
        rethrow;
      } finally {
        _unmuteInFlight = false;
      }
    });
  }

  Future<void> leave({String? successor}) async {
    final id = roomId;
    if (busy || id == null) return;
    busy = true;
    error = null;
    fresh = false;
    notifyListeners();
    try {
      if (micOn) await _media?.localParticipant?.setMicrophoneEnabled(false);
      try {
        await api.leave(id, successor);
      } on ApiFailure catch (e) {
        if (e.status != 404) rethrow;
      }
      await _releaseMedia();
      _finishRoomSummary(completed: true);
      roomId = null;
      _resetInvitationClock();
      joined = null;
      _clearSoloRoomIdleWarning();
      _pendingMute = false;
      _restoreMicAfterReconnect = false;
      draft = '';
      draftMentions = [];
      draftReplyTo = null;
      pendingComments.clear();
      clearActivityDraft();
    } catch (e) {
      error = e;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> updateRoomSettings({
    required String title,
    required String topic,
    required int maxStageSeats,
  }) async {
    final id = roomId;
    final currentRoom = joined;
    if (_closed ||
        busy ||
        id == null ||
        !connected ||
        !fresh ||
        currentRoom?.role != 'HOST') {
      throw const ApiFailure(403);
    }
    title = title.trim();
    topic = topic.trim();
    if (!validRoomDetails(title, topic)) {
      throw ArgumentError('Invalid room details');
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _saveRoomSettings(
        id,
        title: title,
        topic: topic,
        maxStageSeats: maxStageSeats,
      );
      if (roomId == id) await refreshAfterCurrent();
    } catch (e) {
      error = e;
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _saveRoomSettings(
    String id, {
    required String title,
    required String topic,
    required int maxStageSeats,
  }) async {
    try {
      final response = await api.updateSettings(
        id,
        title: title,
        topic: topic,
        maxStageSeats: maxStageSeats,
      );
      _applyRoomMetadata(id, response.data as Map<String, dynamic>);
    } catch (mutationError) {
      final settingsApplied = await _roomSettingsMatchServer(
        id,
        title: title,
        topic: topic,
        maxStageSeats: maxStageSeats,
      );
      if (!settingsApplied) {
        await refresh();
        rethrow;
      }
    }
  }

  Future<bool> _roomSettingsMatchServer(
    String id, {
    required String title,
    required String topic,
    required int maxStageSeats,
  }) async {
    try {
      final response = await api.room(id);
      final data = response.data as Map<String, dynamic>;
      final settingsMatch =
          data['title'] == title &&
          (data['topic'] as String? ?? '') == topic &&
          data['maxStageSeats'] == maxStageSeats;
      if (!settingsMatch) return false;

      try {
        _applyRoomMetadata(id, data);
      } catch (_) {}
      return true;
    } catch (_) {
      return false;
    }
  }

  void _applyRoomMetadata(String id, Map<String, dynamic> data) {
    if (roomId != id || joined == null) return;
    joined = joined!.withRoomMetadata(data);
    notifyListeners();
  }

  Future<void> closeRoom() async {
    final id = roomId;
    if (_closed ||
        busy ||
        id == null ||
        !connected ||
        !fresh ||
        joined?.role != 'HOST') {
      throw const ApiFailure(403);
    }
    busy = true;
    error = null;
    fresh = false;
    notifyListeners();
    try {
      await _stopMicrophoneBeforeRoomClose();
      final closeError = await _closeRoomRemotely(id);
      if (closeError != null) {
        await refresh();
        error = closeError;
        throw closeError;
      }
      unavailableRoom = (roomId: id, ended: true);
      await _releaseClosedRoomSession();
    } catch (e) {
      error = e;
      rethrow;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> _stopMicrophoneBeforeRoomClose() async {
    if (!micOn) return;
    try {
      await _media?.localParticipant?.setMicrophoneEnabled(false);
    } catch (_) {
      try {
        await _releaseMedia();
      } catch (_) {}
    }
  }

  Future<Object?> _closeRoomRemotely(String id) async {
    try {
      await api.closeRoom(id);
      return null;
    } catch (mutationError) {
      if (_isClosedRoom(mutationError)) return null;
      try {
        await api.room(id);
      } on ApiFailure catch (readError) {
        if (_isClosedRoom(readError)) return null;
      } catch (_) {}
      return mutationError;
    }
  }

  Future<void> _releaseClosedRoomSession() async {
    try {
      await _releaseMedia();
    } catch (_) {}
    _finishRoomSummary(completed: true);
    roomId = null;
    _resetInvitationClock();
    joined = null;
    _clearSoloRoomIdleWarning();
    _pendingMute = false;
    _restoreMicAfterReconnect = false;
    draft = '';
    draftMentions = [];
    draftReplyTo = null;
    pendingComments.clear();
    clearActivityDraft();
  }

  Future<bool> transferHost(String member) async {
    final id = roomId;
    if (_closed ||
        busy ||
        id == null ||
        !connected ||
        !fresh ||
        joined?.role != 'HOST' ||
        member == joined?.hostId) {
      error = const ApiFailure(403);
      notifyListeners();
      return false;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      try {
        await api.transferHost(id, member);
      } catch (mutationError) {
        if (!await _hostTransferWasApplied(id, member)) {
          error = mutationError;
          return false;
        }
      }
      if (_closed || roomId != id) return false;
      await refreshAfterCurrent();
      return !_closed && roomId == id;
    } catch (e) {
      if (!_closed && roomId == id) error = e;
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> kickParticipant(String actor, String target) async {
    final id = roomId;
    final current = joined;
    if (_closed ||
        busy ||
        id == null ||
        !connected ||
        !fresh ||
        current == null ||
        !current.canModerate(actor, target)) {
      error = const ApiFailure(403);
      notifyListeners();
      return false;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      try {
        await api.kickParticipant(id, target);
      } catch (mutationError) {
        if (await _participantRemainsAfterKickError(id, target)) {
          if (roomId == id) await refreshAfterCurrent();
          if (roomId == id) error = mutationError;
          return false;
        }
      }
      if (_closed || roomId != id) return false;
      await refreshAfterCurrent();
      return !_closed && roomId == id;
    } catch (e) {
      if (!_closed && roomId == id) error = e;
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> _hostTransferWasApplied(String id, String targetUserId) async {
    if (roomId == id) await refreshAfterCurrent();
    return roomId == id &&
        fresh &&
        joined?.hostId == targetUserId &&
        joined?.role != 'HOST';
  }

  Future<bool> _participantRemainsAfterKickError(
    String id,
    String targetUserId,
  ) async {
    try {
      final participants = (await api.participants(id)).data as List;
      return participants.cast<Map<String, dynamic>>().any(
        (participant) => participant['userId'] == targetUserId,
      );
    } catch (_) {
      return true;
    }
  }

  bool _isClosedRoom(Object error) =>
      error is ApiFailure &&
      error.status == 404 &&
      error.problemType ==
          'urn:SadaFM:live-communication:problem:voice-room-not-found';

  bool _isPresencePending(Object error) =>
      error is ApiFailure &&
      error.status == 403 &&
      error.problemType == 'urn:SadaFM:live-communication:problem:not-in-room';

  Future<void> _releaseMedia() {
    if (_mediaReleaseFailure case final failure?) return Future.error(failure);
    return _releasingMedia ??= _releaseOwnedAudio().whenComplete(() {
      _releasingMedia = null;
    });
  }

  Future<void> _releaseOwnedAudio() async {
    try {
      await _disposeMedia();
      if (_ownsAudio) {
        await _stopPlayback?.call();
        _ownsAudio = false;
        _audioGate?.release(this);
      }
    } catch (e) {
      _mediaReleaseFailure = e;
      rethrow;
    }
  }

  Future<void> _disposeMedia() async {
    // A native start already queued on the main thread must settle before
    // attempting stop. Keep the shared lease throughout both operations.
    try {
      await _preparingAudio;
    } catch (_) {
      // Even a rejected start is followed by a best-effort native stop.
    }
    _lastHandRaiseEvent = null;
    _handRaiseCueCooldown
      ..stop()
      ..reset();
    _roomElapsed.stop();
    _micIntent++;
    _invalidateSnapshot();
    _reactionExpiry?.cancel();
    _stageInviteExpiry?.cancel();
    _stageInviteExpiry = null;
    _engagementDeadlineTimer?.cancel();
    _engagementDeadlineTimer = null;
    _deadlineReads.clear();
    _seatCountdown?.cancel();
    _seatCountdown = null;
    _clearActivityPacing();
    _networkModeTimer?.cancel();
    _networkModeTimer = null;
    _pendingNetworkMode = null;
    _sendingNetworkMode = false;
    _reportedNetworkMode = 'OPTIMAL';
    _lastNetworkModeAttempt = null;
    // A received invitation survives a media reconnect in this room. Its
    // actions remain disabled until a fresh authoritative snapshot arrives.
    reactionBursts = [];
    final events = _events, media = _media, connecting = _connectingMedia;
    _activityAudioUpdate?.cancel();
    _activityAudioUpdate = null;
    _activitySpeakerId = null;
    _events = null;
    _media = null;
    try {
      await events?.dispose();
    } finally {
      if (media != null) {
        try {
          await media.disconnect();
          if (connecting != null) {
            try {
              await connecting;
            } catch (_) {
              // Disconnect normally rejects an in-flight connect.
            }
            // A connection that won the race is also torn down.
            if (media.connectionState != lk.ConnectionState.disconnected) {
              await media.disconnect();
            }
          }
        } finally {
          await media.dispose();
        }
      }
    }
  }

  @override
  void dispose() {
    _closed = true;
    _resetInvitationClock();
    _clearActivityPacing();
    _lastRoomSummary = null;
    unawaited(_releaseMedia().catchError((Object _) {}));
    super.dispose();
  }
}
