import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/dpop_auth_service.dart';
import '../config/app_config.dart';
import 'sse_parser.dart';

/// Tolerant Dart 3 sealed union for `/api/v1/notifications/stream`.
/// Unknown future event names decode into `SseUnknownEvent` and never throw.
sealed class SadaStreamEvent {
  const SadaStreamEvent();
}

final class SseNotificationEvent extends SadaStreamEvent {
  const SseNotificationEvent({required this.payload, this.eventId});
  final Map<String, Object?> payload;
  final String? eventId;
}

final class SseDmEvent extends SadaStreamEvent {
  const SseDmEvent({required this.eventName, required this.payload});
  final String eventName;
  final Map<String, Object?> payload;
}

final class SseRelationshipEvent extends SadaStreamEvent {
  const SseRelationshipEvent({
    required this.userId,
    required this.following,
    required this.followsMe,
  });

  final String userId;
  final bool following;
  final bool followsMe;
}

final class SseUnknownEvent extends SadaStreamEvent {
  const SseUnknownEvent({required this.eventName, required this.rawData});
  final String? eventName;
  final String rawData;
}

/// Lifecycle-aware mobile SSE client for `/api/v1/notifications/stream`.
///
/// Replaces web multi-tab Web Locks / BroadcastChannel with single-process
/// pause/resume + exponential backoff (2s..30s) and 45s idle watchdog.
final class NotificationStreamClient {
  NotificationStreamClient({
    required AppConfig config,
    required DpopAuthService authService,
    Dio? streamDio,
  }) : _config = config,
       _authService = authService,
       _dio = streamDio ?? Dio();

  static const _streamPath = '/v1/notifications/stream';
  static const _baseRetry = Duration(seconds: 2);
  static const _maxRetry = Duration(seconds: 30);
  static const _idleTimeout = Duration(seconds: 45);
  static const _maxRemainderBytes = 128 * 1024;

  final AppConfig _config;
  final DpopAuthService _authService;
  final Dio _dio;

  final _controller = StreamController<SadaStreamEvent>.broadcast();
  CancelToken? _activeCancel;
  Timer? _retryTimer;
  Timer? _idleTimer;
  String? _lastEventId;
  int _attempt = 0;
  bool _running = false;
  bool _disposed = false;

  Stream<SadaStreamEvent> get events => _controller.stream;

  void start() {
    if (_disposed || _running) return;
    _running = true;
    unawaited(_connect());
  }

  /// Called on mobile backgrounding (`paused`/`hidden`) to release socket cleanly.
  void pause() {
    _running = false;
    _retryTimer?.cancel();
    _idleTimer?.cancel();
    _activeCancel?.cancel('app_backgrounded');
    _activeCancel = null;
  }

  void resetForAccountChange() {
    pause();
    _lastEventId = null;
    _attempt = 0;
  }

  void dispose() {
    _disposed = true;
    pause();
    unawaited(_controller.close());
    _dio.close(force: true);
  }

  Future<void> _connect() async {
    if (!_running || _disposed) return;

    final cancelToken = CancelToken();
    _activeCancel = cancelToken;

    try {
      final url = _config.resolveApiUri(_streamPath).toString();
      final authHeaders = await _authService.buildAuthHeaders(
        method: 'GET',
        url: url,
      );

      final response = await _dio.get<ResponseBody>(
        url,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          headers: {
            ...authHeaders.toHeaderMap(),
            'Accept': 'text/event-stream',
            'Cache-Control': 'no-cache',
            if (_lastEventId != null) 'Last-Event-ID': _lastEventId!,
          },
        ),
      );

      _attempt = 0;
      _armIdleWatchdog(cancelToken);

      var remainder = '';
      final stream = response.data?.stream;
      if (stream == null) throw StateError('Empty SSE stream body');

      await for (final chunk in stream) {
        if (!_running || cancelToken.isCancelled) break;
        _armIdleWatchdog(cancelToken);

        final decoded = utf8.decode(chunk, allowMalformed: true);
        final batch = parseSseFrames('$remainder$decoded');
        remainder = batch.remainder.length > _maxRemainderBytes
            ? ''
            : batch.remainder;

        for (final frame in batch.events) {
          if (frame.id != null && frame.id!.isNotEmpty) {
            _lastEventId = frame.id;
          }
          _controller.add(_decodeFrame(frame));
        }
      }
    } catch (_) {
      // Fall through to reconnect backoff when still active.
    } finally {
      _idleTimer?.cancel();
      if (_running && !_disposed) {
        _scheduleReconnect();
      }
    }
  }

  void _armIdleWatchdog(CancelToken token) {
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleTimeout, () {
      if (!token.isCancelled) token.cancel('sse_idle_timeout');
    });
  }

  void _scheduleReconnect() {
    _retryTimer?.cancel();
    final factor = pow(2, min(_attempt, 4)).toInt();
    final delayMs = min(
      _baseRetry.inMilliseconds * factor,
      _maxRetry.inMilliseconds,
    );
    _attempt++;
    _retryTimer = Timer(Duration(milliseconds: delayMs), () {
      if (_running && !_disposed) unawaited(_connect());
    });
  }

  SadaStreamEvent _decodeFrame(RawSseFrame frame) {
    Map<String, Object?>? jsonMap;
    try {
      final decoded = jsonDecode(frame.data);
      if (decoded is Map) jsonMap = decoded.cast<String, Object?>();
    } catch (_) {
      return SseUnknownEvent(eventName: frame.event, rawData: frame.data);
    }

    if (jsonMap == null) {
      return SseUnknownEvent(eventName: frame.event, rawData: frame.data);
    }

    final eventName = frame.event ?? '';
    return switch (eventName) {
      'relationship' => SseRelationshipEvent(
        userId: (jsonMap['userId'] as String?) ?? '',
        following: jsonMap['following'] == true,
        followsMe: jsonMap['followsMe'] == true,
      ),
      final name when name.startsWith('dm.') || name.startsWith('messaging.') =>
        SseDmEvent(eventName: name, payload: jsonMap),
      '' || 'notification' => SseNotificationEvent(
        payload: jsonMap,
        eventId: frame.id,
      ),
      _ => SseUnknownEvent(eventName: frame.event, rawData: frame.data),
    };
  }
}

final notificationStreamClientProvider = Provider<NotificationStreamClient>((
  ref,
) {
  final client = NotificationStreamClient(
    config: ref.watch(appConfigProvider),
    authService: ref.watch(dpopAuthServiceProvider),
  );
  ref.onDispose(client.dispose);
  return client;
});
