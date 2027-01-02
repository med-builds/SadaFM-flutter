import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/dpop_auth_service.dart';
import '../auth/session_coordinator.dart';
import '../config/app_config.dart';
import 'api_error.dart';

final RegExp _publicAvatarPathRe = RegExp(
  r'^/api/v1/users/[^/]+/avatar/[^/]+$',
);
const _accountKey = 'sada_account';

/// Authenticated requests are origin-scoped, never follow redirects and use
/// fresh SDK proofs. The backend does not implement resource-server nonces.
final class DpopAuthInterceptor extends QueuedInterceptor {
  DpopAuthInterceptor({
    required Dio retryDio,
    required AppConfig config,
    required DpopAuthService authService,
    required void Function(String) onSessionExpired,
  }) : _retryDio = retryDio,
       _config = config,
       _authService = authService,
       _onSessionExpired = onSessionExpired;

  final Dio _retryDio;
  final AppConfig _config;
  final DpopAuthService _authService;
  final void Function(String) _onSessionExpired;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    try {
      if (!Uri.parse(options.path).hasScheme) {
        final resolved = _config.resolveApiUri(options.path);
        options.baseUrl = '${resolved.scheme}://${resolved.authority}';
        options.path = resolved.hasQuery
            ? '${resolved.path}?${resolved.query}'
            : resolved.path;
      }
      final uri = options.uri;
      if (!_config.isTrustedApiUri(uri)) throw StateError('Untrusted API URL.');
      options.followRedirects = false;
      if (options.method.toUpperCase() == 'GET' &&
          _publicAvatarPathRe.hasMatch(uri.path)) {
        return handler.next(options);
      }
      final account = _authService.userId;
      if (account == null) throw StateError('Sign in required.');
      options.extra[_accountKey] = account;
      options.headers.addAll(
        (await _authService.buildAuthHeaders(
          method: options.method,
          url: uri.toString(),
          expectedUserId: account,
        )).toHeaderMap(),
      );
      handler.next(options);
    } catch (error) {
      handler.reject(DioException(requestOptions: options, error: error));
    }
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final options = err.requestOptions;
    final account = options.extra[_accountKey];
    if (err.response?.statusCode != 401 ||
        account is! String ||
        account != _authService.userId) {
      return handler.next(_normalizeError(err));
    }

    try {
      final headers = await _authService.buildAuthHeaders(
        method: options.method,
        url: options.uri.toString(),
        expectedUserId: account,
        forceRefresh: true,
      );
      final retry = options.copyWith(
        headers: {...options.headers, ...headers.toHeaderMap()},
        data: options.data is FormData
            ? (options.data as FormData).clone()
            : options.data,
        followRedirects: false,
      );
      return handler.resolve(await _retryDio.fetch<dynamic>(retry));
    } on DioException catch (retryError) {
      if (retryError.response?.statusCode == 401) _onSessionExpired(account);
      return handler.next(_normalizeError(retryError));
    } catch (_) {
      // Do not falsely expire an account on transient refresh/network errors.
      return handler.next(_normalizeError(err));
    }
  }

  DioException _normalizeError(DioException err) => err.copyWith(
    error: ApiError.fromDioException(
      err,
      redactPrivateDm: privateMessagingApiRe.hasMatch(
        err.requestOptions.uri.toString(),
      ),
    ),
  );
}

final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final authService = ref.watch(dpopAuthServiceProvider);
  final baseOptions = BaseOptions(
    baseUrl: config.apiBaseUrl,
    connectTimeout: const Duration(seconds: 12),
    receiveTimeout: const Duration(seconds: 20),
    sendTimeout: const Duration(seconds: 20),
    followRedirects: false,
    headers: const {'Accept': 'application/json'},
  );
  final dio = Dio(baseOptions);
  final retryDio = Dio(baseOptions);
  dio.interceptors.add(
    DpopAuthInterceptor(
      retryDio: retryDio,
      config: config,
      authService: authService,
      onSessionExpired: (account) {
        unawaited(ref.read(sessionCoordinatorProvider).expireSession(account));
      },
    ),
  );
  ref.onDispose(() {
    dio.close(force: true);
    retryDio.close(force: true);
  });
  return dio;
});
