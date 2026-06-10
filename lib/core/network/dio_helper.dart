import 'package:dio/dio.dart';
import 'package:mosques_app/core/network/endpoint_constants.dart';

class DioHelper {
  static late Dio dio;

  static void init() {
    final options = BaseOptions(
      baseUrl: EndpointConstants.baseUrl,
      receiveDataWhenStatusError: true,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      sendTimeout: const Duration(seconds: 15),
      headers: <String, dynamic>{'Content-Type': 'application/json'},
    );

    dio = Dio(options);

    // Prevent duplicate interceptors when init() called multiple times
    dio.interceptors.removeWhere((i) => i is LogInterceptor);

    dio.interceptors.add(
      LogInterceptor(
        requestHeader: true,
        requestBody: false,
        responseHeader: true,
        responseBody: false,
        // Use DioException to log errors; keep print minimal in production
        logPrint: (object) {},
      ),
    );
  }

  static Future<Response> getData({
    required String endpoint,
    Map<String, dynamic>? queryParameters,
  }) async {
    final Response res = await dio.get(
      endpoint,
      queryParameters: queryParameters,
    );
    return res;
  }
}
