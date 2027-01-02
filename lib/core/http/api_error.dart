import 'dart:convert';
import 'package:dio/dio.dart';

/// Matches `src/app/core/http/private-messaging-path.ts`.
final RegExp privateMessagingApiRe = RegExp(
  r'/(?:api/)?v1/(?:conversations|message-requests|dm)(?:/|\?|$)',
);

/// Matches `src/app/core/http/api-error.ts`.
const Map<String, String> _problemMessages = {
  'urn:SadaFM:user:problem:user-not-found': 'Profile not found.',
  'urn:SadaFM:user:problem:no-learning-language':
      'Add a language you’re learning to see matches.',
  'urn:SadaFM:live-communication:problem:voice-room-not-found':
      'This room isn’t open anymore.',
  'urn:SadaFM:live-communication:problem:already-on-stage': 'Already on stage.',
  'urn:SadaFM:live-communication:problem:stage-invite-already-pending':
      'Invite already sent.',
  'urn:SadaFM:live-communication:problem:stage-invite-not-found':
      'This invite expired or was canceled.',
  'urn:SadaFM:live-communication:problem:kicked-from-room':
      'You were removed from this room.',
  'urn:SadaFM:live-communication:problem:not-a-participant':
      'They left the room.',
  'urn:SadaFM:live-communication:problem:comment-not-found': 'Message not found.',
  'urn:SadaFM:live-communication:problem:media-server-error':
      'Audio connection failed. Try again.',
  'urn:SadaFM:live-communication:problem:media-server-unreachable':
      "Audio isn't available right now. Try again soon.",
  'urn:SadaFM:proxy:problem:upstream-unavailable':
      "SadaFM isn't responding right now. Try again in a bit.",
};

final RegExp _problemDocumentRe =
    RegExp(r'^application/problem\+json(?:\s*;|$)', caseSensitive: false);

final class HttpProblem {
  const HttpProblem({required this.type, required this.status});

  final String type;
  final int status;
}

/// Normalized RFC 9457 error produced by the HTTP layer; features never parse raw Dio responses.
final class ApiError implements Exception {
  const ApiError({
    required this.type,
    required this.status,
    required this.summary,
  });

  factory ApiError.fromDioException(
    DioException exception, {
    bool redactPrivateDm = false,
  }) {
    if (exception.type == DioExceptionType.connectionTimeout ||
        exception.type == DioExceptionType.receiveTimeout ||
        exception.type == DioExceptionType.sendTimeout) {
      return const ApiError(
        type: 'about:blank',
        status: 408,
        summary: 'Timed out. Try again.',
      );
    }

    if (exception.type == DioExceptionType.connectionError) {
      return const ApiError(
        type: 'about:blank',
        status: 0,
        summary: "Can't reach SadaFM right now. Try again soon.",
      );
    }

    final response = exception.response;
    final status = response?.statusCode ?? 0;
    final contentType = response?.headers.value('content-type') ?? '';
    final isProblemDoc = !redactPrivateDm || _problemDocumentRe.hasMatch(contentType);

    final body =
        (isProblemDoc || status == 403) ? _parseBody(response?.data) : null;
    final rawType = isProblemDoc ? (body?['type']) : null;
    final type = redactPrivateDm
        ? _sanitizePrivateProblemType(rawType)
        : (rawType is String ? rawType : 'about:blank');

    final detail = redactPrivateDm
        ? null
        : _firstNonEmptyString(body, const ['detail', 'message', 'title']);

    final pendingRequest = redactPrivateDm &&
        status == 403 &&
        ['code', 'detail', 'message']
            .any((key) => body?[key] == 'REQUEST_PENDING_LIMIT');

    final summary = pendingRequest
        ? 'Wait for this person to accept your message request.'
        : _messageFor(
            status: status,
            type: type,
            detail: detail,
            retryAfter: response?.headers.value('retry-after'),
            privateDm: redactPrivateDm,
          );

    return ApiError(
      type: type,
      status: status,
      summary: summary ?? 'Something went wrong.',
    );
  }

  final String type;
  final int status;
  final String summary;

  @override
  String toString() => 'ApiError($status, $type): $summary';
}

({String message, HttpProblem? problem}) describeHttpFailure(
  Object error,
  String fallback,
) {
  if (error is ApiError) {
    return (
      message: error.summary,
      problem: HttpProblem(type: error.type, status: error.status),
    );
  }
  if (error is DioException && error.error is ApiError) {
    final apiError = error.error! as ApiError;
    return (
      message: apiError.summary,
      problem: HttpProblem(type: apiError.type, status: apiError.status),
    );
  }
  return (message: fallback, problem: null);
}

Map<String, Object?>? _parseBody(Object? data) {
  if (data is Map<String, Object?>) return data;
  if (data is Map) return data.cast<String, Object?>();
  if (data is String && data.isNotEmpty) {
    try {
      final decoded = jsonDecode(data);
      if (decoded is Map) return decoded.cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }
  return null;
}

String? _firstNonEmptyString(Map<String, Object?>? body, List<String> keys) {
  if (body == null) return null;
  for (final key in keys) {
    final value = body[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

String _sanitizePrivateProblemType(Object? rawType) {
  if (rawType is! String || rawType.length > 240) return 'about:blank';
  final uri = Uri.tryParse(rawType);
  if (uri == null) return 'about:blank';
  final validScheme = uri.scheme == 'https' || uri.scheme == 'urn';
  if (validScheme &&
      uri.userInfo.isEmpty &&
      !uri.hasQuery &&
      !uri.hasFragment) {
    return rawType;
  }
  return 'about:blank';
}

String? _messageFor({
  required int status,
  required String type,
  required String? detail,
  required String? retryAfter,
  required bool privateDm,
}) {
  final mapped = _problemMessages[type];
  if (mapped != null) return mapped;

  if (!privateDm) {
    if (type == 'urn:SadaFM:live-communication:problem:stage-full' &&
        detail == null) {
      return 'Stage is full right now.';
    }
    if (type == 'urn:SadaFM:live-communication:problem:not-in-room' &&
        (detail?.contains('has not joined room') ?? false)) {
      return 'You left this room. Rejoin to continue.';
    }
  }

  return switch (status) {
    0 => "Can't reach SadaFM right now. Try again soon.",
    401 => 'Sign in to continue.',
    403 => detail ?? (privateDm ? 'Messaging unavailable.' : "You can't do that here."),
    404 => detail ?? "We couldn't find that.",
    408 || 504 => 'Timed out. Try again.',
    429 => _rateLimitMessage(retryAfter, detail, privateDm),
    >= 500 => "Can't reach SadaFM right now. Try again soon.",
    _ => privateDm ? null : (detail ?? 'Something went wrong.'),
  };
}

String _rateLimitMessage(String? retryAfter, String? detail, bool privateDm) {
  final seconds = int.tryParse((retryAfter ?? '').trim());
  if (seconds != null && seconds > 0 && (!privateDm || seconds <= 9999)) {
    return 'Too many tries. Wait ${seconds}s.';
  }
  return detail ??
      (privateDm
          ? 'Too many requests. Try again shortly.'
          : 'Slow down and try again in a bit.');
}
