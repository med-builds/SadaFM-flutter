import 'dart:async';

import 'package:sadafm_mobile/core/network/api_client.dart';
import 'package:sadafm_mobile/features/rooms/data/room_api.dart';

/// Optional remote END registration, separate from the local activity and
/// audio lifetime. One account-scoped API and one ephemeral ActivityKit token
/// per room session. Nothing in this layer creates a notification opt-in.
class RoomLiveActivityRegistration {
  ({RoomApi api, String roomId, String activityId})? _session;
  String? _fcmToken, _pushToken;
  (String, String)? _attemptedPair;
  bool _attempted = false, _revoked = false, _retryable = false;
  DateTime? _lastAttempt;
  int _retryCount = 0;
  Future<void> _tail = Future.value();

  bool get canRequestToken =>
      _session != null && !_revoked && _fcmToken != null;

  void bind({
    required RoomApi? api,
    required String roomId,
    required String activityId,
    required String? fcmToken,
  }) {
    if (_session?.roomId != roomId ||
        _session?.activityId != activityId ||
        !identical(_session?.api, api)) {
      end();
      if (api == null) return;
      _session = (api: api, roomId: roomId, activityId: activityId);
    }
    if (_session == null || _revoked) return;
    if (fcmToken != null &&
        (fcmToken.length < 10 ||
            fcmToken.length > 4096 ||
            !RegExp(r'^[A-Za-z0-9_:\-.]+$').hasMatch(fcmToken))) {
      fcmToken = null;
    }
    if (fcmToken == null && _attempted) {
      // Opt-out is terminal for this registration. A later opt-in can
      // register a new room activity, not recreate an old revoked binding.
      _revoke();
      _revoked = true;
      return;
    }
    if (_fcmToken == fcmToken) return;
    _fcmToken = fcmToken;
    _register();
  }

  void receiveToken(String activityId, String pushToken) {
    if (_session?.activityId != activityId ||
        _revoked ||
        pushToken.length < 32 ||
        pushToken.length > 512 ||
        pushToken.length.isOdd ||
        !RegExp(r'^[0-9a-f]+$').hasMatch(pushToken)) {
      return;
    }
    if (_pushToken == pushToken) return;
    _pushToken = pushToken;
    _register();
  }

  void dismissed(String activityId) {
    if (_session?.activityId != activityId || _revoked) return;
    _revoke();
    _revoked = true;
  }

  /// A foreground recovery may retry a transient registration failure after
  /// a quiet cooldown, including a possible early presence-webhook denial.
  /// Retry at most once per token pair; never loop on an older backend.
  void resume() {
    final last = _lastAttempt;
    if (_retryable &&
        _retryCount == 0 &&
        last != null &&
        DateTime.now().difference(last) >= const Duration(minutes: 1)) {
      _register(retry: true);
    }
  }

  void _register({bool retry = false}) {
    final session = _session;
    final fcm = _fcmToken;
    final push = _pushToken;
    if (session == null ||
        fcm == null ||
        push == null ||
        _revoked ||
        (!retry && _attemptedPair == (fcm, push))) {
      return;
    }
    if (retry) {
      _retryCount++;
    } else {
      _retryCount = 0;
    }
    _attemptedPair = (fcm, push);
    _retryable = false;
    _lastAttempt = DateTime.now();
    // Revocation must also follow an ambiguous response.
    _attempted = true;
    _enqueue(() async {
      if (_session != session ||
          _revoked ||
          _fcmToken != fcm ||
          _pushToken != push) {
        return;
      }
      try {
        final response = await session.api.registerLiveActivity(
          session.roomId,
          session.activityId,
          fcmToken: fcm,
          pushToken: push,
        );
        if (response.status != 204) throw const ApiFailure(502);
      } on ApiFailure catch (error) {
        if (_session == session && !_revoked && _attemptedPair == (fcm, push)) {
          _retryable =
              error.status == 403 || error.status == 429 || error.status >= 500;
        }
      } catch (_) {
        if (_session == session && !_revoked && _attemptedPair == (fcm, push)) {
          _retryable = true;
        }
      }
    });
  }

  void _revoke() {
    final session = _session;
    if (session == null || !_attempted) return;
    _attempted = false;
    _enqueue(() async {
      try {
        await session.api.revokeLiveActivity(
          session.roomId,
          session.activityId,
        );
      } catch (_) {
        // Local dismissal never waits for a network mutation. The server
        // independently expires/revokes the binding and rechecks device ownership.
      }
    });
  }

  void end() {
    _revoke();
    _session = null;
    _fcmToken = null;
    _pushToken = null;
    _attemptedPair = null;
    _lastAttempt = null;
    _retryCount = 0;
    _retryable = false;
    _revoked = false;
  }

  void _enqueue(Future<void> Function() work) {
    _tail = _tail.then((_) => work());
  }

  Future<void> get settled => _tail;
}
