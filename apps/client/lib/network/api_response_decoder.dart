import 'dart:convert';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

class ApiResponseDecoder {
  // Maximum seconds a Duration can represent without overflowing.
  static const _maxDurationSeconds =
      0x7fffffffffffffff ~/ Duration.microsecondsPerSecond;

  static Object? decode(http.StreamedResponse response, List<int> bodyBytes) {
    final statusCode = response.statusCode;
    if (statusCode >= 200 && statusCode < 300) {
      if (bodyBytes.isEmpty) {
        return null;
      }
      try {
        final text = utf8.decode(bodyBytes);
        return jsonDecode(text);
      } on FormatException {
        throw ApiException(
          kind: ApiExceptionKind.response,
          code: 'invalid_response',
          message: 'Invalid JSON response',
          statusCode: statusCode,
        );
      }
    }

    if (statusCode >= 300 && statusCode < 400) {
      throw ApiException(
        kind: ApiExceptionKind.response,
        code: 'http_error',
        message: 'HTTP $statusCode',
        statusCode: statusCode,
      );
    }

    final serverError = _tryParseServerError(bodyBytes);
    if (serverError != null) {
      final retryAfter = statusCode == 429
          ? _parseRetryAfter(response.headers['retry-after'])
          : null;
      throw ApiException(
        kind: ApiExceptionKind.server,
        code: serverError.$1,
        message: serverError.$2,
        statusCode: statusCode,
        retryAfter: retryAfter,
      );
    }

    throw ApiException(
      kind: ApiExceptionKind.response,
      code: 'http_error',
      message: 'HTTP $statusCode',
      statusCode: statusCode,
    );
  }

  static (String, String)? _tryParseServerError(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is! Map) {
        return null;
      }
      final code = decoded['code'];
      final message = decoded['message'];
      if (code is! String || code.isEmpty) {
        return null;
      }
      if (message is! String || message.isEmpty) {
        return null;
      }
      return (code, message);
    } on FormatException {
      return null;
    }
  }

  static Duration? _parseRetryAfter(String? value) {
    if (value == null) {
      return null;
    }
    final trimmed = value.trim();
    if (!RegExp(r'^[0-9]+$').hasMatch(trimmed)) {
      return null;
    }
    final seconds = int.tryParse(trimmed);
    if (seconds == null || seconds > _maxDurationSeconds) {
      return null;
    }
    return Duration(seconds: seconds);
  }
}
