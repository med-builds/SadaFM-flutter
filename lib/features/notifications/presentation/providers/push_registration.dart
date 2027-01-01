import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sadafm_mobile/features/notifications/data/native_push.dart';
import 'package:sadafm_mobile/features/notifications/data/notifications_api.dart';

enum PushStatus { unavailable, off, busy, waiting, on, denied, failed }

typedef PushAccount = ({String id, NotificationsApi api});
typedef PushOpen = ({String accountId, String location});

/// Identity of one binding, not just a user ID. A new authenticated client
/// may replace an earlier session for the same member.
class _PushBinding {
  const _PushBinding(this.id, this.api);
  final String id;
  final NotificationsApi api;
}

final pushDeviceProvider = Provider<PushDevice>((_) => FirebasePushDevice());
final pushRegistrationProvider = Provider((ref) {
  final registration = PushRegistration(ref.watch(pushDeviceProvider));
  final lifecycle = AppLifecycleListener(onResume: registration.refresh);
  ref.onDispose(() {
    lifecycle.dispose();
    registration.dispose();
  });
  return registration;
});

final pushOpenProvider = StreamProvider<PushOpen>(
  (ref) => ref.watch(pushRegistrationProvider).opens,
);

/// The single device-token owner. Serialize opt-in, refresh, revoke and account
/// changes; remember intent before a network write so process death is safe.
class PushRegistration extends ChangeNotifier {
  PushRegistration(this.device)
    : status = device.configured ? PushStatus.off : PushStatus.unavailable;

  final PushDevice device;
  PushStatus status;
  bool optedIn = false;
  bool _revocationPending = false;
  bool get revocationPending => _revocationPending;
  _PushBinding? _target, _queuedRefresh;
  bool _bound = false, _disposed = false;
  String? _registeredToken;
  Future<void> _tail = Future.value();
  StreamSubscription<String>? _rotation;
  StreamSubscription<Map<String, dynamic>>? _taps;
  final _opens = StreamController<PushOpen>.broadcast();
  Stream<PushOpen> get opens => _opens.stream;
  bool _initialRead = false;

  void _status(PushStatus next) {
    status = next;
    if (!_disposed) notifyListeners();
  }

  Future<void> _queue(Future<void> Function() operation) {
    final future = _tail.then((_) async {
      if (!_disposed) await operation();
    });
    _tail = future.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return future;
  }

  void bind(PushAccount? account) {
    if (!device.configured) return;
    if (_bound &&
        _target?.id == account?.id &&
        identical(_target?.api.http, account?.api.http)) {
      return;
    }
    _bound = true;
    final binding = account == null
        ? null
        : _PushBinding(account.id, account.api);
    _target = binding;
    _queuedRefresh = null;
    _registeredToken = null;
    optedIn = false;
    _revocationPending = false;
    // bind runs from the app's build; notify after the queued restore begins.
    status = PushStatus.busy;
    unawaited(_queue(() => _restore(binding)));
  }

  bool _current(_PushBinding? account) =>
      !_disposed && identical(_target, account);

  void _statusFor(_PushBinding? account, PushStatus value) {
    if (_current(account)) _status(value);
  }

  /// Live Activity updates may only use the already-confirmed iOS push token
  /// for this account. Never create a token or prompt for push permission here.
  String? confirmedIosToken(String accountId) =>
      !_disposed &&
          device.platform == 'ios' &&
          _target?.id == accountId &&
          optedIn &&
          (status == PushStatus.on || status == PushStatus.busy)
      ? _registeredToken
      : null;

  Future<void> _start() async {
    await device.initialize();
    if (_disposed) return;
    _rotation ??= device.tokenChanges.listen((token) {
      if (token != _registeredToken) refresh();
    }, onError: (Object _) {});
    _taps ??= device.opened.listen(_open, onError: (Object _) {});
  }

  Future<void> _restore(_PushBinding? account) async {
    try {
      if (!_current(account)) return;
      final saved = await device.readConsent();
      if (!_current(account)) return;
      if (saved != null && saved.accountId != account?.id) {
        // Never send an old token DELETE with a new account's credentials.
        await _start();
        if (!_current(account)) return;
        await device.deleteToken();
        await device.saveConsent(null);
        _registeredToken = null;
      }
      if (account == null || !_current(account)) {
        _statusFor(account, PushStatus.off);
        return;
      }
      if (saved?.accountId != account.id) {
        optedIn = false;
        _revocationPending = false;
        _status(PushStatus.off);
        return;
      }
      if (!saved!.enabled || _revocationPending) {
        await _finishRevocation(account);
        return;
      }
      optedIn = true;
      await _sync(account);
    } catch (_) {
      _statusFor(account, PushStatus.failed);
    }
  }

  Future<void> enable() {
    final account = _target;
    return _queue(() async {
      if (account == null ||
          !_current(account) ||
          !device.configured ||
          _revocationPending) {
        return;
      }
      _status(PushStatus.busy);
      try {
        final previous = await device.readConsent();
        if (!_current(account)) return;
        if (previous?.accountId == account.id && !previous!.enabled) {
          await _finishRevocation(account);
          return;
        }
        if (previous != null && previous.accountId != account.id) {
          await _start();
          if (!_current(account)) return;
          await device.deleteToken();
          await device.saveConsent(null);
        }
        await _start();
        if (!_current(account)) return;
        if (!_initialRead && previous?.accountId != account.id) {
          _initialRead = true;
          await device.initialOpen();
        }
        if (!_current(account)) return;
        final allowed = await device.permission(request: true);
        if (!_current(account)) return;
        if (!allowed) {
          if (previous?.accountId == account.id) await _revoke(account);
          _statusFor(account, PushStatus.denied);
          return;
        }
        await device.saveConsent(
          previous?.accountId == account.id
              ? previous
              : (accountId: account.id, token: null, enabled: true),
        );
        if (!_current(account)) return;
        optedIn = true;
        await _sync(account);
      } catch (_) {
        _statusFor(account, PushStatus.failed);
      }
    });
  }

  void refresh() {
    final account = _target;
    if (account == null ||
        (!optedIn && !_revocationPending) ||
        identical(_queuedRefresh, account)) {
      return;
    }
    // Retain one trailing refresh during a register/revoke. The newest token
    // must be read from the device, even when it rotated during the POST.
    _queuedRefresh = account;
    unawaited(
      _queue(() async {
        if (identical(_queuedRefresh, account)) _queuedRefresh = null;
        if (!_current(account)) return;
        if (_revocationPending) {
          await _finishRevocation(account);
        } else {
          await _sync(account);
        }
      }),
    );
  }

  Future<void> retry() {
    final account = _target;
    return _queue(() async {
      if (account != null && _current(account)) await _restore(account);
    });
  }

  Future<void> _sync(_PushBinding account) async {
    if (!_current(account) || !optedIn || _revocationPending) return;
    _status(PushStatus.busy);
    try {
      await _start();
      if (!_current(account)) return;
      final allowed = await device.permission();
      if (!_current(account)) return;
      if (!allowed) {
        await _revoke(account);
        _statusFor(account, PushStatus.denied);
        return;
      }
      final saved = await device.readConsent();
      if (!_current(account)) return;
      if (saved?.accountId != account.id) {
        optedIn = false;
        _registeredToken = null;
        _status(PushStatus.off);
        return;
      }
      if (!saved!.enabled) {
        await _finishRevocation(account);
        return;
      }
      final token = await device.token();
      if (!_current(account)) return;
      if (token == null) {
        _status(PushStatus.waiting);
        return;
      }
      if (token.length < 10 ||
          token.length > 4096 ||
          !RegExp(r'^[A-Za-z0-9_:\-.]+$').hasMatch(token)) {
        throw StateError('Invalid FCM token');
      }
      if (saved.token != null && saved.token != token) {
        await account.api.removePush(saved.token!);
        if (!_current(account)) return;
        _registeredToken = null;
      }
      if (!_current(account)) return;
      // Record before POST, so an ambiguous registration can still be revoked.
      await device.saveConsent((
        accountId: account.id,
        token: token,
        enabled: true,
      ));
      if (!_current(account)) return;
      if (_registeredToken != token) {
        await account.api.registerPush(token, device.platform);
        if (!_current(account)) return;
        _registeredToken = token;
      }
      if (!_current(account)) return;
      _status(PushStatus.on);
      if (!_initialRead) {
        _initialRead = true;
        final data = await device.initialOpen();
        if (data != null && _current(account)) _open(data);
      }
    } catch (_) {
      _statusFor(account, PushStatus.failed);
    }
  }

  Future<void> disable() {
    final account = _target;
    return _queue(() async {
      if (account != null && _current(account)) {
        await _finishRevocation(account);
      }
    });
  }

  Future<void> _finishRevocation(_PushBinding account) async {
    if (!_current(account)) return;
    _status(PushStatus.busy);
    try {
      await _revoke(account);
      _statusFor(account, PushStatus.off);
    } catch (_) {
      _statusFor(account, PushStatus.failed);
    }
  }

  /// Must run before auth credentials are cleared. If neither revocation nor
  /// vendor invalidation succeeds, keep the account and surface a retry.
  Future<void> beforeSignOut({bool accountDeleted = false}) {
    final account = _target;
    return _queue(() async {
      if (!device.configured || account == null) return;
      if (!_current(account)) throw StateError('Account changed');
      _status(PushStatus.busy);
      try {
        await _revoke(account, accountDeleted: accountDeleted);
        if (!_current(account)) throw StateError('Account changed');
        _status(PushStatus.off);
      } catch (_) {
        _statusFor(account, PushStatus.failed);
        rethrow;
      }
    });
  }

  Future<void> _revoke(
    _PushBinding account, {
    bool accountDeleted = false,
  }) async {
    _registeredToken = null; // Stop accepting taps while revocation runs.
    if (_current(account)) {
      optedIn = false;
      _revocationPending = true;
    }
    final saved = await device.readConsent();
    if (saved?.accountId != account.id) {
      if (_current(account)) {
        optedIn = false;
        _revocationPending = false;
        _registeredToken = null;
      }
      return;
    }
    // Persist opt-out before the network call. A restart after an ambiguous
    // revoke retries deletion instead of silently re-registering the token.
    try {
      await device.saveConsent((
        accountId: account.id,
        token: saved!.token,
        enabled: false,
      ));
    } catch (_) {
      // Attempt both independent revocation paths even if storage failed.
    }
    bool revoked = saved?.token == null || accountDeleted;
    if (!revoked) {
      try {
        await account.api.removePush(saved!.token!);
        revoked = true;
      } catch (_) {
        // Vendor invalidation is an independent privacy fallback.
      }
    }
    try {
      await _start();
      await device.deleteToken();
      revoked = true;
    } catch (_) {
      if (!revoked) rethrow;
    }
    await device.saveConsent(null);
    if (_current(account)) {
      optedIn = false;
      _revocationPending = false;
      _registeredToken = null;
    }
  }

  void _open(Map<String, dynamic> data) {
    final account = _target;
    if (account == null ||
        !optedIn ||
        _disposed ||
        (status != PushStatus.on &&
            !(status == PushStatus.busy && _registeredToken != null))) {
      return;
    }
    final location = pushLocation(data, account.id);
    if (location != null) {
      _opens.add((accountId: account.id, location: location));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_rotation?.cancel());
    unawaited(_taps?.cancel());
    unawaited(_opens.close());
    super.dispose();
  }
}

/// Normal notification payloads lack accountId; open the authenticated inbox
/// instead of trusting their URL. DM notices are explicitly account-scoped.
String? pushLocation(Map<String, dynamic> data, String accountId) {
  final uuid = RegExp(
    r'^[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$',
  );
  bool id(Object? value) => value is String && uuid.hasMatch(value);
  if (data['accountId'] != null && data['accountId'] != accountId) return null;
  if (data['type'] == 'MESSAGING_NOTICE') {
    if (data['accountId'] != accountId || !id(data['conversationId'])) {
      return null;
    }
    return '/chat/${data['conversationId']}';
  }
  if (id(data['notificationId']) &&
      const {
        'HOST_WENT_LIVE',
        'ROOM_DIRECT_INVITE',
        'COMMENT_MENTION',
        'COMMENT_REPLY',
        'NEW_FOLLOWER',
      }.contains(data['type'])) {
    return '/alerts';
  }
  return null;
}
