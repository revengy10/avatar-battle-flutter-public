import 'package:avatarx/common/auth_expired_listener.dart';
import 'package:avatarx/di/injection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:injectable/injectable.dart';

@singleton
class ApiClient {
  static const String baseUrl = String.fromEnvironment(
    'BASE_URL',
    defaultValue: 'https://backend.invalid',
  );
  static const String assetBaseUrl = String.fromEnvironment(
    'BASE_URL',
    defaultValue: 'https://backend.invalid',
  );

  final Dio _dio;

  ApiClient()
    : _dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
        ),
      ) {
    _dio.interceptors.add(authExpiryInterceptor(_dio));
  }

  Dio get client => _dio;
}

/// Marks a request that has already been retried once after a 401, so a
/// still-failing token can't put us in a retry loop.
const String _retriedFlag = 'auth_retried';

/// Recovers from backend 401s without involving the user.
///
/// There is no sign-in UI: the install id + secret are a permanent credential,
/// so an expired access token is re-claimed silently via [handleAuthExpired]
/// and the failed request is replayed with the fresh token. Only if the
/// re-login itself fails does the error reach the caller.
///
/// Install this on any `Dio` that talks to the backend with the user's access
/// token — the standalone Dios in [LivePortraitService] and [StreamService]
/// each need to add it explicitly because they don't share [ApiClient.client].
Interceptor authExpiryInterceptor(Dio dio) => InterceptorsWrapper(
  onError: (e, handler) async {
    final request = e.requestOptions;
    final recoverable =
        e.response?.statusCode == 401 &&
        request.extra[_retriedFlag] != true &&
        !request.path.contains('auth/device/');

    if (!recoverable) {
      handler.next(e);
      return;
    }

    if (!await handleAuthExpired()) {
      handler.next(e);
      return;
    }

    final token = await getIt<FlutterSecureStorage>().read(key: 'access_token');
    request.extra[_retriedFlag] = true;
    if (token != null) {
      request.headers['Authorization'] = 'Bearer $token';
    }

    try {
      handler.resolve(await dio.fetch(request));
    } on DioException catch (err) {
      handler.next(err);
    }
  },
);
