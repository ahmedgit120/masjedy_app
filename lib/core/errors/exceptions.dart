import 'package:dio/dio.dart';

abstract class Failure implements Exception {
  final String message;
  final int statusCode;

  const Failure(this.message, [this.statusCode = 0]);
}

class ServerFailure extends Failure {
  const ServerFailure(super.message, [super.statusCode = 0]);

  factory ServerFailure.fromDioError(DioException dioError) {
    switch (dioError.type) {
      case DioExceptionType.connectionTimeout:
        return ServerFailure('connection Time Out With Api Server');

      case DioExceptionType.sendTimeout:
        return ServerFailure('Time Out with Api Server');

      case DioExceptionType.receiveTimeout:
        return ServerFailure('Time Out with Api Server');

      case DioExceptionType.badResponse:
        return ServerFailure.fromResponse(
          dioError.response?.statusCode,
          dioError.response?.data,
        );

      case DioExceptionType.cancel:
        return ServerFailure('Request to Api Server was Cancelled');

      case DioExceptionType.unknown:
        return ServerFailure('No Internet Connection');

      default:
        return ServerFailure('Opps There was an Error Please try again later');
    }
  }

  factory ServerFailure.fromResponse(int? statusCode, dynamic response) {
    if (statusCode == 400 ||
        statusCode == 401 ||
        statusCode == 403 ||
        statusCode == 422) {
      final msg = response is Map && response['message'] != null
          ? response['message'].toString()
          : 'Bad Request';
      return ServerFailure(msg, statusCode ?? 0);
    } else if (statusCode == 404) {
      return const ServerFailure('Not Found', 404);
    } else if (statusCode == 500) {
      return const ServerFailure('Internal Server Error', 500);
    } else {
      return const ServerFailure(
        'Opps There was an Error Please try again later',
      );
    }
  }
}
