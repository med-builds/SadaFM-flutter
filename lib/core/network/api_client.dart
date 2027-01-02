import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:sadafm_mobile/core/network/service_origin.dart';

/// Retry transient transport and gateway failures, not authorization failures,
/// invalid responses, or programming errors. All delays are bounded.
bool _isTransientReadFailure(Object error) {
  if (error is ApiFailure) {
    return error.status == 408 ||
        error.status == 429 ||
        const {500, 502, 503, 504}.contains(error.status);
  }
  return error is http.ClientException || error is TimeoutException;
}

/// Longest server-requested wait a single retry delay will honour. A longer
/// `Retry-After` is not slept through: [ApiClient]'s elapsed budget rejects
/// it and the failure surfaces instead.
const maxRetryAfter = Duration(seconds: 30);

/// Deterministic bounded backoff (1s, 2s, 4s, 8s), raised to the server's
/// `Retry-After` when that asks for a longer wait. [ApiClient] adds jitter
/// on top of the exponential part; the `Retry-After` floor is never jittered
/// below. Returns null when the failure must not be retried.
Duration? transientReadRetryDelay(int retryCount, Object error) {
  if (retryCount >= 4 || !_isTransientReadFailure(error)) return null;
  final backoff = Duration(seconds: 1 << retryCount);
  final retryAfter = error is ApiFailure ? error.retryAfter : null;
  if (retryAfter == null || retryAfter <= backoff) return backoff;
  return retryAfter > maxRetryAfter ? maxRetryAfter : retryAfter;
}

/// Parses a `Retry-After` header (delta-seconds or HTTP-date). Returns null
/// for a missing, malformed, or already-elapsed value.
Duration? parseRetryAfter(String? header, {DateTime? now}) {
  final value = header?.trim();
  if (value == null || value.isEmpty) return null;
  final seconds = int.tryParse(value);
  if (seconds != null) {
    return seconds > 0 ? Duration(seconds: seconds) : null;
  }
  final date = _parseHttpDate(value);
  if (date == null) return null;
  final wait = date.difference(now ?? DateTime.now());
  return wait > Duration.zero ? wait : null;
}

const _httpMonths = {
  'Jan': 1,
  'Feb': 2,
  'Mar': 3,
  'Apr': 4,
  'May': 5,
  'Jun': 6,
  'Jul': 7,
  'Aug': 8,
  'Sep': 9,
  'Oct': 10,
  'Nov': 11,
  'Dec': 12,
};

/// IMF-fixdate only (`Wed, 21 Oct 2015 07:28:00 GMT`), the form servers are
/// required to generate; anything else is treated as no header.
DateTime? _parseHttpDate(String value) {
  final match = RegExp(
    r'^[A-Z][a-z]{2}, (\d{2}) ([A-Z][a-z]{2}) (\d{4}) '
    r'(\d{2}):(\d{2}):(\d{2}) GMT$',
  ).firstMatch(value);
  if (match == null) return null;
  final month = _httpMonths[match.group(2)];
  if (month == null) return null;
  return DateTime.utc(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(1)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
  );
}

/// The caller owns the injected HTTP client and token lifecycle.
/// No logging of tokens or response content.
class ApiClient {
  ApiClient({
    required this.origin,
    required this.client,
    required this.accessToken,
    this.requestHeaders,
    this.allowLocalDevelopmentHttp = false,
    this.retrySleeper,
    this.renewCredentials,
    this.onUnauthorized,
    this.retryBudget = const Duration(seconds: 25),
    this.retryRandom,
    this.retryClock,
  }) {
    if (!isSupportedServiceOrigin(
      origin,
      allowLocalDevelopmentHttp: allowLocalDevelopmentHttp,
    )) {
      throw ArgumentError(
        'Configure an HTTPS service origin or the explicit local proxy origin.',
      );
    }
  }
  final Uri origin;
  final http.Client client;
  final Future<String> Function() accessToken;
  final Future<Map<String, String>> Function(Uri uri, String method)?
  requestHeaders;
  final bool allowLocalDevelopmentHttp;

  /// Test seam for the bounded read-retry backoff; defaults to real delay.
  final Future<void> Function(Duration)? retrySleeper;

  /// Forced credential renewal (refresh-token grant), invoked once per
  /// request after a 401 before that request is retried with fresh headers.
  /// Concurrent 401s share one in-flight renewal.
  final Future<void> Function()? renewCredentials;

  /// Invoked when a request still returns 401 after the bounded renewal
  /// retry (or renewal itself fails, or no renewal is configured). The
  /// session layer uses this to drop to the signed-out gate; the 401 still
  /// propagates to the caller.
  final void Function()? onUnauthorized;

  /// Elapsed budget for transient retries, so gate reads (profile, rooms)
  /// cannot strand the account gate behind minutes of backoff: no retry is
  /// scheduled if its delay would end past the budget, and a retry attempt's
  /// timeout is capped to the time left. Zero or negative disables
  /// transient retries. Overridable per request.
  final Duration retryBudget;

  /// Test seams for retry jitter and the elapsed-budget clock.
  final math.Random? retryRandom;
  final DateTime Function()? retryClock;

  Future<void>? _renewalInFlight;

  /// Whether a forced renewal is wired up (used by the SSE opener).
  bool get canRenewCredentials => renewCredentials != null;

  /// Runs [renewCredentials], sharing one in-flight renewal between
  /// concurrent 401s instead of stampeding the token endpoint.
  Future<void> renewCredentialsOnce() {
    final renew = renewCredentials;
    if (renew == null) return Future<void>.value();
    return _renewalInFlight ??= () async {
      try {
        await renew();
      } finally {
        _renewalInFlight = null;
      }
    }();
  }

  /// Signals a terminal 401 to the session layer. See [onUnauthorized].
  void notifyUnauthorized() => onUnauthorized?.call();

  Future<Map<String, String>> headersForRequest(Uri uri, String method) async {
    final provider = requestHeaders;
    if (provider != null) {
      final headers = await provider(uri, method.toUpperCase());
      if (!headers.keys.any((name) => name.toLowerCase() == 'authorization')) {
        throw StateError('Authentication required');
      }
      return headers;
    }

    final token = (await accessToken()).trim();
    if (token.isEmpty) throw StateError('Authentication required');
    return {'Authorization': 'Bearer $token'};
  }

  /// Transient gateway/transport failures retry with jittered bounded
  /// backoff (a cold dyno or proxy blip at startup must not strand
  /// Rooms/Profile on a manual retry), honouring `Retry-After` and the
  /// elapsed [retryBudget]. GETs retry by default; pass
  /// `retryTransient: false` to opt a GET out, or `retryTransient: true` to
  /// opt in a read-only batch POST (allowlisted call sites only — mutations
  /// must never opt in). Every attempt mints fresh auth headers, so a DPoP
  /// proof is never replayed.
  ///
  /// A 401 is handled separately, for any method: credentials are forcibly
  /// renewed once and the request retried once with fresh headers (a 401
  /// means the request was rejected before processing). A second 401 — or a
  /// failed renewal — notifies [onUnauthorized] and rethrows.
  Future<ApiResponse> request(
    String method,
    List<String> segments, {
    Map<String, String>? query,
    Object? body,
    List<int>? bodyBytes,
    String? contentType,
    String? etag,
    bool mergePatch = false,
    bool? retryTransient,
    Duration? retryBudget,
  }) async {
    final normalizedMethod = method.toUpperCase();
    final retrying = retryTransient ?? normalizedMethod == 'GET';
    final budget = retryBudget ?? this.retryBudget;
    final clock = retryClock ?? DateTime.now;
    final started = clock();
    var renewed = false;
    var transientAttempt = 0;
    for (;;) {
      try {
        return await _requestOnce(
          normalizedMethod,
          segments,
          query: query,
          body: body,
          bodyBytes: bodyBytes,
          contentType: contentType,
          etag: etag,
          mergePatch: mergePatch,
          timeout: _attemptTimeout(
            retrying,
            budget,
            clock().difference(started),
          ),
        );
      } catch (error, stack) {
        if (error is ApiFailure && error.status == 401) {
          if (!renewed && canRenewCredentials) {
            renewed = true;
            try {
              await renewCredentialsOnce();
            } catch (_) {
              notifyUnauthorized();
              Error.throwWithStackTrace(error, stack);
            }
            continue;
          }
          notifyUnauthorized();
          rethrow;
        }
        if (!retrying) rethrow;
        final delay = _retryDelay(transientAttempt, error);
        if (delay == null) rethrow;
        // Never schedule a retry whose wait ends past the elapsed budget;
        // surface the failure (e.g. 429 try-later) instead of sleeping on.
        if (clock().difference(started) + delay >= budget) rethrow;
        transientAttempt++;
        await (retrySleeper ?? Future<void>.delayed)(delay);
      }
    }
  }

  /// Per-attempt timeout: the usual 20s, capped to the retry budget left so
  /// a retrying read finishes inside its budget instead of adding a full
  /// 20s attempt after it.
  Duration _attemptTimeout(bool retrying, Duration budget, Duration elapsed) {
    const cap = Duration(seconds: 20);
    if (!retrying || budget <= Duration.zero) return cap;
    final left = budget - elapsed;
    if (left <= Duration.zero) return cap;
    return left < cap ? left : cap;
  }

  /// Jittered backoff: equal jitter (half fixed, half random) on the
  /// exponential part so concurrent clients do not retry in lockstep,
  /// floored at the server's `Retry-After`.
  Duration? _retryDelay(int attempt, Object error) {
    final floor = transientReadRetryDelay(attempt, error);
    if (floor == null) return null;
    final backoff = Duration(seconds: 1 << attempt);
    final random = retryRandom ?? math.Random();
    final jittered = Duration(
      microseconds: (backoff.inMicroseconds * (0.5 + 0.5 * random.nextDouble()))
          .round(),
    );
    // [floor] is the deterministic delay: the backoff itself, or the capped
    // Retry-After when the server asked for longer. Only the latter binds.
    final retryAfterFloor = floor > backoff ? floor : Duration.zero;
    return jittered > retryAfterFloor ? jittered : retryAfterFloor;
  }

  Future<ApiResponse> _requestOnce(
    String method,
    List<String> segments, {
    Map<String, String>? query,
    Object? body,
    List<int>? bodyBytes,
    String? contentType,
    String? etag,
    bool mergePatch = false,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    if (body != null && bodyBytes != null) {
      throw ArgumentError('Provide a JSON body or raw bytes, not both.');
    }
    if (bodyBytes != null && (contentType == null || contentType.isEmpty)) {
      throw ArgumentError('Raw request bytes require a content type.');
    }
    if (segments.any((s) => s.isEmpty || s == '.' || s == '..')) {
      throw ArgumentError('Invalid API path segment');
    }
    final uri = origin.replace(
      pathSegments: ['api', 'v1', ...segments],
      queryParameters: query,
    );
    final request = http.Request(method, uri)..followRedirects = false;
    request.headers.addAll(await headersForRequest(uri, method));
    request.headers['Accept'] = 'application/json, application/problem+json';
    if (etag != null) request.headers['If-None-Match'] = etag;
    if (body != null) {
      request.headers['Content-Type'] = mergePatch
          ? 'application/merge-patch+json'
          : 'application/json';
      request.bodyBytes = utf8.encode(jsonEncode(body));
    } else if (bodyBytes != null) {
      request.headers['Content-Type'] = contentType!;
      request.bodyBytes = bodyBytes;
    }
    final response = await (() async => http.Response.fromStream(
      await client.send(request),
    ))().timeout(timeout);
    if (response.statusCode == 304 && method == 'GET' && etag != null) {
      return ApiResponse(
        response.statusCode,
        null,
        response.headers['etag'] ?? etag,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      String? type;
      try {
        final content = jsonDecode(utf8.decode(response.bodyBytes));
        if (content is Map && content['type'] is String) {
          type = content['type'] as String;
        }
      } on FormatException {
        // A proxy can return a non-JSON error.
      }
      throw ApiFailure(
        response.statusCode,
        problemType: type,
        retryAfter: parseRetryAfter(response.headers['retry-after']),
      );
    }
    final content = response.bodyBytes.isEmpty
        ? null
        : jsonDecode(utf8.decode(response.bodyBytes));
    return ApiResponse(response.statusCode, content, response.headers['etag']);
  }
}

class ApiResponse {
  const ApiResponse(this.status, this.data, this.etag);
  final int status;
  final Object? data;
  final String? etag;
}

class ApiFailure implements Exception {
  const ApiFailure(this.status, {this.problemType, this.retryAfter});
  final int status;
  final String? problemType;

  /// Server-requested wait from `Retry-After`, when present and parseable.
  final Duration? retryAfter;
  @override
  String toString() => 'API request failed ($status)';
}
