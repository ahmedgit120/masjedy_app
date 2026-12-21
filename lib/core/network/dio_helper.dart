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
