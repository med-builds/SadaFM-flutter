import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/rooms/models/room_live_activity.dart';

final roomLiveActivityProvider = Provider((ref) {
  final bridge = RoomLiveActivityBridge(
    enabled: Platform.isAndroid || Platform.isIOS,
  );
  ref.onDispose(bridge.dispose);
  return bridge;
});

/// A single serialized native surface across room and account replacements.
/// It never owns audio, requests permissions or sends a backend mutation.
class RoomLiveActivityBridge {
  RoomLiveActivityBridge({
    required this.enabled,
    Future<void> Function(String, Object?)? send,
  }) : _send = send ?? _nativeSend;

  final bool enabled;
  final Future<void> Function(String, Object?) _send;
  static const _channel = MethodChannel('sadafm/room_live_activity');

  static Future<void> _nativeSend(String method, Object? args) =>
      _channel.invokeMethod<void>(method, args);

  Object? _owner;
  String? _roomId, _token;
  int? _startedAt, _lastPublishedAt;
  RoomLiveActivityStatus? _status;
  Timer? _deadline;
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
    bool force = false,
  }) {
    if (!enabled || _disposed) return;
    if (roomId == null || status == null) {
      end(owner);
      return;
    }
    final sameSession =
        identical(owner, _owner) && roomId == _roomId && _token != null;
    if (!sameSession) {
      _owner = owner;
      _roomId = roomId;
      final random = Random.secure();
      _token = List.generate(
        16,
        (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      _startedAt = DateTime.now().millisecondsSinceEpoch;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    // Renew an old local freshness deadline on a real room event, not on
    // a periodic network poll. Normal repeated speaker events are deduped.
    final recent =
        _lastPublishedAt != null &&
        now - _lastPublishedAt! < const Duration(minutes: 10).inMilliseconds;
    if (sameSession && _status == status && !force && recent) return;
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
    _queue('sync', {
      'token': _token,
      'startedAt': _startedAt,
      'phase': status.phase.name,
      'microphoneOn': status.microphoneOn,
      'deadline': status.deadlineMillis,
    });
  }

  void end(Object owner) {
    if (!identical(owner, _owner) || _token == null) return;
    _deadline?.cancel();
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
  }
}
