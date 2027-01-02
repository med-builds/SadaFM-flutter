import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:sadafm_mobile/core/network/api_client.dart';

class ServerEvent {
  const ServerEvent(this.name, this.data, this.id);
  final String name, data;
  final String? id;
}

// Room/notification events contain metadata, never binary audio. Bound both
// incomplete lines and multiline events before UTF-8 decoding/concatenation.
const _maxLineBytes = 256 * 1024;
const _maxEventBytes = 1024 * 1024;

// Controller-based throughout this file, not async*: cancelling an async*
// generator parked in await-for/yield* on a quiet stream does not complete
// (or release the socket) until the next event, so dispose would hang
// until a ping or the inactivity timeout. Controllers propagate cancel,
// pause, and resume straight to the body subscription.
Stream<(String, int)> _boundedLines(Stream<List<int>> body) {
  late StreamController<(String, int)> controller;
  StreamSubscription<List<int>>? subscription;
  final buffer = BytesBuilder(copy: false);
  var skipLf = false;
  var first = true;
  var failed = false;

  void fail(Object error, StackTrace stack) {
    if (failed) return;
    failed = true;
    controller.addError(error, stack);
    unawaited(controller.close());
    unawaited(subscription?.cancel());
  }

  controller = StreamController<(String, int)>(
    onListen: () {
      subscription = body.listen(
        (chunk) {
          if (failed) return;
          try {
            for (final byte in chunk) {
              if (skipLf) {
                skipLf = false;
                if (byte == 10) continue;
              }
              if (byte == 10 || byte == 13) {
                final bytes = buffer.takeBytes();
                var line = utf8.decode(bytes);
                // SSE allows exactly one initial UTF-8 BOM.
                if (!first &&
                    bytes.length >= 3 &&
                    bytes[0] == 0xef &&
                    bytes[1] == 0xbb &&
                    bytes[2] == 0xbf) {
                  line = '\ufeff$line';
                }
                first = false;
                skipLf = byte == 13;
                controller.add((line, bytes.length));
              } else {
                if (buffer.length >= _maxLineBytes) {
                  throw const FormatException(
                    'Event stream line exceeds limit',
                  );
                }
                buffer.addByte(byte);
              }
            }
          } catch (error, stack) {
            fail(error, stack);
          }
        },
        onError: fail,
        onDone: () {
          if (failed) return;
          try {
            // Validate a truncated final line, but never dispatch an
            // incomplete event.
            if (buffer.isNotEmpty) utf8.decode(buffer.takeBytes());
          } catch (error, stack) {
            fail(error, stack);
            return;
          }
          unawaited(controller.close());
        },
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () async {
      failed = true;
      await subscription?.cancel();
      subscription = null;
    },
  );
  return controller.stream;
}

Stream<ServerEvent> decodeEvents(Stream<List<int>> body) {
  late StreamController<ServerEvent> controller;
  StreamSubscription<(String, int)>? subscription;
  var dataBytes = 0;
  final data = <String>[];
  var name = 'message';
  String? id;
  var failed = false;

  void fail(Object error, StackTrace stack) {
    if (failed) return;
    failed = true;
    controller.addError(error, stack);
    unawaited(controller.close());
    unawaited(subscription?.cancel());
  }

  controller = StreamController<ServerEvent>(
    onListen: () {
      subscription = _boundedLines(body).listen(
        ((String, int) record) {
          if (failed) return;
          final (line, bytes) = record;
          try {
            if (line.isEmpty) {
              if (data.isNotEmpty) {
                controller.add(
                  ServerEvent(
                    name.isEmpty ? 'message' : name,
                    data.join('\n'),
                    id,
                  ),
                );
              }
              data.clear();
              dataBytes = 0;
              name = 'message';
              return;
            }
            final colon = line.indexOf(':');
            final field = colon == -1 ? line : line.substring(0, colon);
            var value = colon == -1 ? '' : line.substring(colon + 1);
            if (value.startsWith(' ')) value = value.substring(1);
            switch (field) {
              case 'data':
                dataBytes += bytes + 1;
                if (dataBytes > _maxEventBytes) {
                  throw const FormatException(
                    'Event stream event exceeds limit',
                  );
                }
                data.add(value);
              case 'event':
                name = value;
              case 'id':
                if (!value.contains('\u0000')) id = value;
            }
          } catch (error, stack) {
            fail(error, stack);
          }
        },
        onError: fail,
        onDone: () {
          if (!failed) unawaited(controller.close());
        },
      );
    },
    onPause: () => subscription?.pause(),
    onResume: () => subscription?.resume(),
    onCancel: () async {
      failed = true;
      await subscription?.cancel();
      subscription = null;
    },
  );
  return controller.stream;
}

/// Opens one event stream. A 401 gets the same bounded treatment as
/// [ApiClient.request]: forcibly renew credentials once, reopen with fresh
/// DPoP headers; a second 401 (or failed renewal) notifies the session
/// layer via [ApiClient.notifyUnauthorized] and rethrows. Reconnection
/// after transient drops is [reconnectingEvents]' job, not this one's.
Stream<ServerEvent> openEvents(
  ApiClient api,
  http.Client transport,
  List<String> path, {
  String? lastId,
  Map<String, String?>? query,
  bool emitConnected = false,
}) {
  late StreamController<ServerEvent> controller;
  StreamSubscription<ServerEvent>? subscription;
  var cancelled = false;
  var paused = false;
  var renewed = false;

  void fail(Object error, StackTrace stack) {
    if (cancelled) return;
    controller.addError(error, stack);
    unawaited(controller.close());
  }

  void connect() {
    if (cancelled) return;
    // An errored attempt also delivers done; the error handler (renew and
    // reopen, or fail) owns what happens next, not the done handler.
    var errored = false;
    subscription =
        _openEventsOnce(
          api,
          transport,
          path,
          lastId: lastId,
          query: query,
          emitConnected: emitConnected,
        ).listen(
          (event) {
            if (!cancelled) controller.add(event);
          },
          onError: (Object error, StackTrace stack) async {
            errored = true;
            if (error is ApiFailure && error.status == 401) {
              if (!renewed && api.canRenewCredentials) {
                renewed = true;
                try {
                  await api.renewCredentialsOnce();
                } catch (_) {
                  api.notifyUnauthorized();
                  fail(error, stack);
                  return;
                }
                connect();
                return;
              }
              api.notifyUnauthorized();
            }
            fail(error, stack);
          },
          onDone: () {
            if (!cancelled && !errored) unawaited(controller.close());
          },
        );
    if (paused) subscription!.pause();
  }

  controller = StreamController<ServerEvent>(
    onListen: connect,
    onPause: () {
      paused = true;
      subscription?.pause();
    },
    onResume: () {
      paused = false;
      subscription?.resume();
    },
    onCancel: () async {
      cancelled = true;
      await subscription?.cancel();
      subscription = null;
    },
  );
  return controller.stream;
}

Stream<ServerEvent> _openEventsOnce(
  ApiClient api,
  http.Client transport,
  List<String> path, {
  String? lastId,
  Map<String, String?>? query,
  bool emitConnected = false,
}) {
  late StreamController<ServerEvent> controller;
  StreamSubscription<ServerEvent>? body;
  var cancelled = false;
  var paused = false;

  Future<void> start() async {
    try {
      final queryParameters = {
        for (final entry
            in query?.entries ?? const <MapEntry<String, String?>>[])
          if (entry.value != null) entry.key: entry.value!,
      };
      final uri = api.origin.replace(
        pathSegments: ['api', 'v1', ...path],
        queryParameters: queryParameters.isEmpty ? null : queryParameters,
      );
      final req = http.Request('GET', uri)..followRedirects = false;
      req.headers.addAll(await api.headersForRequest(uri, 'GET'));
      req.headers.addAll({
        'Accept': 'text/event-stream',
        'Last-Event-ID': ?lastId,
      });
      final response = await transport
          .send(req)
          .timeout(const Duration(seconds: 20));
      // Never retain an unread body/socket from a gateway error, an HTML
      // page, or a listener that cancelled while connecting.
      if (cancelled ||
          response.statusCode != 200 ||
          response.headers['content-type']
                  ?.split(';')
                  .first
                  .trim()
                  .toLowerCase() !=
              'text/event-stream') {
        await response.stream.listen(null, onError: (Object _) {}).cancel();
        if (cancelled) return;
        if (response.statusCode != 200) {
          throw ApiFailure(
            response.statusCode,
            retryAfter: parseRetryAfter(response.headers['retry-after']),
          );
        }
        throw const FormatException('Expected an event stream');
      }
      if (emitConnected) {
        controller.add(const ServerEvent('connected', '', null));
      }
      body = decodeEvents(response.stream.timeout(const Duration(seconds: 65)))
          .listen(
            controller.add,
            onError: (Object error, StackTrace stack) {
              if (!cancelled) controller.addError(error, stack);
              unawaited(controller.close());
            },
            onDone: () => unawaited(controller.close()),
          );
      if (paused) body!.pause();
    } catch (error, stack) {
      if (!cancelled) {
        controller.addError(error, stack);
        await controller.close();
      }
    }
  }

  controller = StreamController<ServerEvent>(
    onListen: () => unawaited(start()),
    onPause: () {
      paused = true;
      body?.pause();
    },
    onResume: () {
      paused = false;
      body?.resume();
    },
    onCancel: () async {
      cancelled = true;
      await body?.cancel();
      body = null;
    },
  );
  return controller.stream;
}

/// Whether a dropped/failed event stream is worth reconnecting. Auth and
/// routing failures (401 after the bounded renewal in [openEvents], 403,
/// 404) and malformed streams are terminal: reconnecting would loop forever
/// against a definitive answer.
bool _isReconnectable(Object error) {
  if (error is ApiFailure) {
    return error.status == 408 ||
        error.status == 429 ||
        const {500, 502, 503, 504}.contains(error.status);
  }
  return error is http.ClientException || error is TimeoutException;
}

/// Jittered exponential reconnect delay: 1s, 2s, 4s, … capped at
/// [maxBackoff] (~30s), equal jitter so clients do not reconnect in
/// lockstep, floored at the server's `Retry-After` up to the same cap.
Duration sseReconnectDelay(
  int failures,
  Object? error, {
  Duration maxBackoff = const Duration(seconds: 30),
  math.Random? random,
}) {
  final shift = failures < 0 ? 0 : (failures > 5 ? 5 : failures);
  var backoff = Duration(seconds: 1 << shift);
  if (backoff > maxBackoff) backoff = maxBackoff;
  final jittered = Duration(
    microseconds:
        (backoff.inMicroseconds *
                (0.5 + 0.5 * (random ?? math.Random()).nextDouble()))
            .round(),
  );
  final retryAfter = error is ApiFailure ? error.retryAfter : null;
  if (retryAfter == null || retryAfter <= jittered) return jittered;
  return retryAfter > maxBackoff ? maxBackoff : retryAfter;
}

/// [openEvents] with unbounded reconnection for transient drops: jittered
/// backoff capped at ~30s (see [sseReconnectDelay]), failure count reset on
/// a successful connect and on every received event (ping included), and
/// `Last-Event-ID` resumed from the last event seen. Terminal failures
/// (401/403/404, malformed stream) still surface as stream errors.
///
/// Integration point for the feature-owned reconnect loops (discovery feed,
/// notification inbox, room availability): replace their bounded
/// `transientReadRetryDelay` retry with this stream and drop the outer
/// retry, so the two backoffs do not multiply.
Stream<ServerEvent> reconnectingEvents(
  ApiClient api,
  http.Client transport,
  List<String> path, {
  String? lastId,
  Map<String, String?>? query,
  bool emitConnected = false,
  Duration maxBackoff = const Duration(seconds: 30),
  Future<void> Function(Duration)? sleeper,
  math.Random? random,
}) {
  late StreamController<ServerEvent> controller;
  StreamSubscription<ServerEvent>? subscription;
  Completer<void>? wake;
  var cancelled = false;
  var paused = false;

  Future<void> run() async {
    var failures = 0;
    var resumeId = lastId;
    while (!cancelled) {
      final dropped = Completer<Object?>();
      subscription =
          openEvents(
            api,
            transport,
            path,
            lastId: resumeId,
            query: query,
            emitConnected: true,
          ).listen(
            (event) {
              // Connect, ping, or real event: the stream is healthy, so
              // the next drop starts backoff from the bottom again.
              failures = 0;
              if (event.id != null) resumeId = event.id;
              if (event.name == 'connected' && !emitConnected) return;
              if (!cancelled) controller.add(event);
            },
            onError: (Object error, StackTrace _) {
              if (!dropped.isCompleted) dropped.complete(error);
            },
            onDone: () {
              if (!dropped.isCompleted) dropped.complete(null);
            },
          );
      if (paused) subscription!.pause();
      final error = await dropped.future;
      await subscription?.cancel();
      subscription = null;
      if (cancelled) return;
      if (error != null && !_isReconnectable(error)) {
        controller.addError(error);
        await controller.close();
        return;
      }
      final delay = sseReconnectDelay(
        failures++,
        error,
        maxBackoff: maxBackoff,
        random: random,
      );
      wake = Completer<void>();
      await Future.any([
        (sleeper ?? Future<void>.delayed)(delay),
        wake!.future,
      ]);
      wake = null;
    }
  }

  controller = StreamController<ServerEvent>(
    onListen: () => unawaited(run()),
    onPause: () {
      paused = true;
      subscription?.pause();
    },
    onResume: () {
      paused = false;
      subscription?.resume();
    },
    onCancel: () async {
      cancelled = true;
      if (wake != null && !wake!.isCompleted) wake!.complete();
      await subscription?.cancel();
      subscription = null;
    },
  );
  return controller.stream;
}
