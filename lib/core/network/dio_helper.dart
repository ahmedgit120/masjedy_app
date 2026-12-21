import 'package:dio/dio.dart';
import 'package:mosques_app/core/network/endpoint_constants.dart';

class DioHelper {
  /// Hard cap on an Aladhan response body. A legitimate timings
  /// payload is a few KB; anything beyond this is a broken or
  /// hostile endpoint and must not be buffered into memory.
  static const int maxResponseBytes = 256 * 1024;

  static Dio? _dio;

  /// Lazily initialized so a caller in any isolate (or before main's
  /// init) gets a working client instead of LateInitializationError.
  static Dio get dio => _dio ??= _create();

  static Dio _create() {
    final options = BaseOptions(
      baseUrl: EndpointConstants.baseUrl,
      receiveDataWhenStatusError: true,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      headers: <String, dynamic>{
        'Content-Type': 'application/json',
        'User-Agent': 'Masjedy/1.0 (Flutter prayer app)',
      },
    );

    return Dio(options);
  }

  static void init() {
    _dio ??= _create();
  }

  static Future<Response> getData({
    required String endpoint,
    Map<String, dynamic>? queryParameters,
  }) async {
    final cancelToken = CancelToken();
    final Response res = await dio.get(
      endpoint,
      queryParameters: queryParameters,
      cancelToken: cancelToken,
      onReceiveProgress: (received, total) {
        if (received > maxResponseBytes ||
            (total > maxResponseBytes && received > 0)) {
          cancelToken.cancel(
            'Response exceeded $maxResponseBytes bytes',
          );
        }
      },
    );
    return res;
  }
}
