import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/dpop_auth_service.dart';
import '../config/app_config.dart';
import 'api_error.dart';

final RegExp _publicAvatarPathRe = RegExp(r'/v1/users/[^/]+/avatar/[^/]+$');
final RegExp _socketTicketPathRe =
    RegExp(r'/conversations/socket-ticket(?:\?|$)');

const _retryStageKey = 'sada_dpop_retry_stage';

/// Atomic DPoP + token refresh interceptor matching `auth-bearer.interceptor.ts`.
///
/// Uses `QueuedInterceptor` so concurrent 401s queue behind a single refresh,
/// retries through a dedicated interceptor-free `_retryDio` (preventing
/// `QueuedInterceptor` deadlocks), re-signs a fresh DPoP proof on every attempt,
/// chains Stage 1 (`DPoP-Nonce` challenge) into Stage 2 (forced Auth0 refresh)
/// when both nonce and token are stale, and normalizes all errors into `ApiError`.
final class DpopAuthInterceptor extends QueuedInterceptor {
  DpopAuthInterceptor({
    required Dio retryDio,
    required AppConfig config,
    required DpopAuthService authService,
    required void Function() onSessionExpired,
  })  : _retryDio = retryDio,
        _config = config,
        _authService = authService,
        _onSessionExpired = onSessionExpired;

  final Dio _retryDio;
  final AppConfig _config;
  final DpopAuthService _authService;
  final void Function() _onSessionExpired;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    if (!options.path.startsWith('http://') &&
        !options.path.startsWith('https://')) {
      final resolved = _config.resolveApiUri(options.path);
      options.baseUrl = '${resolved.scheme}://${resolved.authority}';
      options.path = resolved.hasQuery
          ? '${resolved.path}?${resolved.query}'
          : resolved.path;
    }
    final uri = options.uri;
    if (options.method.toUpperCase() == 'GET' &&
        _publicAvatarPathRe.hasMatch(uri.path)) {
      return handler.next(options);
    }

    if (!await _authService.hasValidSession()) {
      return handler.next(options);
    }

    try {
      final headers = await _authService.buildAuthHeaders(
        method: options.method,
        url: uri.toString(),
      );
      options.headers.addAll(headers.toHeaderMap());
      handler.next(options);
    } catch (error) {
      handler.reject(
        DioException(
          requestOptions: options,
          error: error,
          type: DioExceptionType.unknown,
        ),
      );
    }
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    _authService.updateServerNonce(response.headers.value('dpop-nonce'));
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final response = err.response;
    final options = err.requestOptions;
    var serverNonce = response?.headers.value('dpop-nonce');
    _authService.updateServerNonce(serverNonce);

    final status = response?.statusCode;
    var stage = (options.extra[_retryStageKey] as int?) ?? 0;

    if (status == 401 && stage < 2) {
      final isSocketTicket = options.method.toUpperCase() == 'POST' &&
          _socketTicketPathRe.hasMatch(options.uri.toString());
      final shouldTryNonceFirst =
          stage == 0 && (serverNonce != null || isSocketTicket);

      DioException? lastErr;

      // Stage 1: retry with a fresh DPoP proof (e.g., server nonce challenge or socket ticket).
      if (shouldTryNonceFirst) {
        try {
          final res = await _retryAttempt(
            options: options,
            stage: 1,
            forceRefresh: false,
            nonceOverride: serverNonce,
          );
          return handler.resolve(res);
        } on DioException catch (retryErr) {
          serverNonce = retryErr.response?.headers.value('dpop-nonce') ?? serverNonce;
          _authService.updateServerNonce(serverNonce);
          if (retryErr.response?.statusCode != 401) {
            return handler.next(_normalizeError(retryErr));
          }
          lastErr = retryErr;
          stage = 1;
        }
      }

      // Stage 2: force refresh the Auth0 access token and re-sign a fresh proof.
      try {
        final res = await _retryAttempt(
          options: options,
          stage: 2,
          forceRefresh: true,
          nonceOverride: serverNonce,
        );
        return handler.resolve(res);
      } on DioException catch (retryErr) {
        _authService.updateServerNonce(
          retryErr.response?.headers.value('dpop-nonce'),
        );
        if (retryErr.response?.statusCode == 401) {
          _onSessionExpired();
        }
        return handler.next(_normalizeError(retryErr));
      } catch (_) {
        if (lastErr != null) {
          return handler.next(_normalizeError(lastErr));
        }
        rethrow;
      }
    }

    if (status == 401 && stage >= 2) {
      _onSessionExpired();
    }

    handler.next(_normalizeError(err));
  }

  Future<Response<dynamic>> _retryAttempt({
    required RequestOptions options,
    required int stage,
    required bool forceRefresh,
    required String? nonceOverride,
  }) async {
    final headers = await _authService.buildAuthHeaders(
      method: options.method,
      url: options.uri.toString(),
      forceRefresh: forceRefresh,
      nonceOverride: nonceOverride,
    );
    final retriedOptions = options.copyWith(
      headers: {
        ...options.headers,
        ...headers.toHeaderMap(),
      },
      extra: {
        ...options.extra,
        _retryStageKey: stage,
      },
    );
    final retryResponse = await _retryDio.fetch<dynamic>(retriedOptions);
    _authService.updateServerNonce(retryResponse.headers.value('dpop-nonce'));
    return retryResponse;
  }

  DioException _normalizeError(DioException err) {
    final redactPrivateDm =
        privateMessagingApiRe.hasMatch(err.requestOptions.uri.toString());
    final apiError = ApiError.fromDioException(
      err,
      redactPrivateDm: redactPrivateDm,
    );
    return err.copyWith(error: apiError);
  }
}

final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final authService = ref.watch(dpopAuthServiceProvider);

  final baseOptions = BaseOptions(
    baseUrl: config.apiBaseUrl,
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    sendTimeout: const Duration(seconds: 20),
    headers: const {'Accept': 'application/json'},
  );

  final dio = Dio(baseOptions);
  final retryDio = Dio(baseOptions);

  dio.interceptors.add(
    DpopAuthInterceptor(
      retryDio: retryDio,
      config: config,
      authService: authService,
      onSessionExpired: () {
        ref.read(authSessionProvider.notifier).clear();
      },
    ),
  );

  ref.onDispose(() {
    dio.close();
    retryDio.close();
  });

  return dio;
});
