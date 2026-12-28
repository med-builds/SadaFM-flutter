import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_live_activity_registration.dart';
import 'package:sadafm_mobile/features/rooms/presentation/providers/room_activity_portrait.dart';

final roomLiveActivityProvider = Provider((ref) {
  final bridge = RoomLiveActivityBridge(
    enabled: Platform.isAndroid || Platform.isIOS,
    remoteEnabled:
        Platform.isIOS &&
        const bool.fromEnvironment('SADAFM_REMOTE_LIVE_ACTIVITIES'),
  );
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// A single serialized native surface across room and account replacements.
/// It never owns audio or requests permissions. Optional remote registration
/// uses only the existing confirmed device token.
class RoomLiveActivityBridge {
  RoomLiveActivityBridge({
    required this.enabled,
    this.remoteEnabled = false,
    Future<void> Function(String, Object?)? send,
    Future<Uint8List?> Function(String, Uri?)? loadPortrait,
  }) : _send = send ?? _nativeSend,
       _loadPortrait = loadPortrait ?? loadRoomActivityPortrait {
    if (remoteEnabled) _channel.setMethodCallHandler(_nativeEvent);
  }

  final bool enabled, remoteEnabled;
  final _remote = RoomLiveActivityRegistration();

  Future<void> _nativeEvent(MethodCall call) async {
    final values = call.arguments;
    if (values is! Map || values['token'] != _token || _token == null) return;
    if (call.method == 'pushToken' && values['pushToken'] is String) {
      _remote.receiveToken(_token!, values['pushToken'] as String);
    } else if (call.method == 'activityEnded') {
      _remote.dismissed(_token!);
    }
  }

  final Future<void> Function(String, Object?) _send;
  final Future<Uint8List?> Function(String, Uri?) _loadPortrait;
  final _portraits = <String, Uint8List?>{};
  final _loading = <String>{};
  Uri? _imageOrigin;
  static const _channel = MethodChannel('sadafm/room_live_activity');

  static Future<void> _nativeSend(String method, Object? args) =>
      _channel.invokeMethod<void>(method, args);

  Object? _owner;
  String? _roomId, _token;
  int? _startedAt, _lastPublishedAt;
  RoomLiveActivityStatus? _status;
  Timer? _deadline, _speakerRenewal;
  void Function()? _refresh;
  Future<void> _pending = Future.value();
  int _revision = 0;
  bool _disposed = false;

  /// Untrusted native links may only resolve to this exact active session.
  String? resolve(Object owner, String? token) =>
      token != null && token == _token && identical(owner, _owner)
      ? _roomId
      : null;

  void sync(
    Object owner,
    String? roomId,
    RoomLiveActivityStatus? status, {
    required void Function() refresh,
    RoomApi? remoteApi,
    Uri? imageOrigin,
    String? confirmedFcmToken,
  }) {
    if (!enabled || _disposed) return;
    if (roomId == null || status == null) {
      end(owner);
      return;
    }
    _refresh = refresh;
    final sameSession =
        identical(owner, _owner) && roomId == _roomId && _token != null;
    if (!sameSession) {
      _portraits.clear();
      _loading.clear();
      _owner = owner;
      _roomId = roomId;
      final random = Random.secure();
      _token = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      _startedAt = DateTime.now().millisecondsSinceEpoch;
    }
    _imageOrigin = imageOrigin;
    final allowedBefore = _remote.canRequestToken;
    if (remoteEnabled) {
      _remote.bind(
        api: remoteApi,
        roomId: roomId,
        activityId: _token!,
        fcmToken: confirmedFcmToken,
      );
    }
    final remoteChanged = allowedBefore != _remote.canRequestToken;
    final now = DateTime.now().millisecondsSinceEpoch;
    // Renew an old local freshness deadline on a real room event, not on
    // a periodic network poll. Normal repeated speaker events are deduped.
    final recent =
        _lastPublishedAt != null &&
        now - _lastPublishedAt! <
            (_contextNeedsRenewal(status)
                    ? const Duration(seconds: 30)
                    : const Duration(minutes: 10))
                .inMilliseconds;
    if (sameSession && _status == status && !remoteChanged && recent) {
      _preparePortrait(status);
      return;
    }
    _status = status;
    _lastPublishedAt = now;
    _deadline?.cancel();
    if (status.deadlineMillis case final deadline?) {
      _deadline = Timer(
        Duration(
          milliseconds: max(
            0,
            deadline - DateTime.now().millisecondsSinceEpoch,
          ),
        ),
        refresh,
      );
    }
    _publish(status);
    _preparePortrait(status);
  }

  void _preparePortrait(RoomLiveActivityStatus status) {
    final key = status.speakerAvatar;
    final token = _token;
    if (key == null ||
        token == null ||
        _portraits.containsKey(key) ||
        _loading.length >= 2 ||
        !_loading.add(key)) {
      return;
    }
    unawaited(() async {
      Uint8List? image;
      try {
        image = await _loadPortrait(key, _imageOrigin);
      } catch (_) {
        /* A missing photo keeps the initials fallback. */
      }
      if (_token != token || _disposed) return;
      _loading.remove(key);
      if (_portraits.length >= 12) _portraits.remove(_portraits.keys.first);
      _portraits[key] = image != null && image.length <= 40 * 1024
          ? image
          : null;
      final current = _status;
      if (current != null &&
          current.speakerAvatar == key &&
          _portraits[key] != null &&
          DateTime.now().millisecondsSinceEpoch - (_lastPublishedAt ?? 0) <
              30 * 1000) {
        _publish(current);
      }
      if (current != null && current.speakerAvatar != key) {
        _preparePortrait(current);
      }
    }());
  }

  bool _actionable(RoomLiveActivityStatus status) =>
      status.phase == RoomLiveActivityPhase.yourTurn ||
      status.phase == RoomLiveActivityPhase.activityResponse;

  bool _contextNeedsRenewal(RoomLiveActivityStatus status) =>
      status.speakerName != null || _actionable(status);

  void _publish(RoomLiveActivityStatus status) {
    _speakerRenewal?.cancel();
    // A single local recheck while a named speaker remains active. No HTTP
    // poll, no microphone actions, and no per-second native updates.
    if (_contextNeedsRenewal(status) && _refresh != null) {
      _speakerRenewal = Timer(const Duration(seconds: 31), _refresh!);
    }
    _queue('sync', {
      'token': _token,
      'startedAt': _startedAt,
      'phase': status.phase.name,
      'microphoneOn': status.microphoneOn,
      'deadline': status.deadlineMillis,
      if (status.timerStartedAtMillis != null)
        'timerStartedAt': status.timerStartedAtMillis,
      if (status.roleBadge != null) 'roleBadge': status.roleBadge,
      if (status.language != null) 'language': status.language,
      if (status.participantCount != null)
        'participantCount': status.participantCount,
      if (status.speakerName != null) 'speakerName': status.speakerName,
      'speakerPortrait': ?_portraits[status.speakerAvatar],
      'speakerEnergy': ?status.speakerEnergy,
      'activityKind': ?status.activityKind?.name,
      if (status.stageMic) 'stageMic': true,
      if (status.speakerName != null)
        'speakerExpiresAt': DateTime.now()
            .add(const Duration(seconds: 45))
            .millisecondsSinceEpoch,
      if (_actionable(status))
        'actionExpiresAt': DateTime.now()
            .add(const Duration(seconds: 45))
            .millisecondsSinceEpoch,
      if (_remote.canRequestToken) 'allowRemote': true,
    });
  }

  void resume(Object owner) {
    final status = _status;
    if (!identical(owner, _owner) || status == null) return;
    if (status.phase != RoomLiveActivityPhase.reconnecting) _remote.resume();
    _lastPublishedAt = DateTime.now().millisecondsSinceEpoch;
    _publish(status);
  }

  void end(Object owner) {
    if (!identical(owner, _owner) || _token == null) return;
    _deadline?.cancel();
    _speakerRenewal?.cancel();
    _refresh = null;
    _portraits.clear();
    _loading.clear();
    _remote.end();
    _owner = null;
    _roomId = null;
    _token = null;
    _status = null;
    _startedAt = null;
    _lastPublishedAt = null;
    _queue('end', null);
  }

  void _queue(String method, Object? args) {
    final revision = ++_revision;
    _pending = _pending.then((_) async {
      if (revision != _revision) return;
      try {
        await _send(method, args);
      } on PlatformException {
        // A system may disable Live Activities or reject a background start.
        // Never interrupt the room or loop on a refusal.
      } on MissingPluginException {
        // Older app builds retain the existing in-app player.
      }
    });
  }

  Future<void> get settled => _pending;

  void dispose() {
    if (_owner case final owner?) end(owner);
    _disposed = true;
    if (remoteEnabled) _channel.setMethodCallHandler(null);
  }
}
