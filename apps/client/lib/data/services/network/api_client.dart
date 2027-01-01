import 'dart:async';
import 'dart:convert';

import 'package:gacha/logging/app_logger.dart';
import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'api_response_decoder.dart';
import 'network_timeouts.dart';
import 'request_cancellation.dart';

class ApiClient {
  ApiClient({
    required String baseUrl,
    http.Client? httpClient,
    this.timeout = defaultTimeout,
  }) : _baseUrl = _normalizeBaseUrl(baseUrl),
       _client = httpClient ?? http.Client();

  static const defaultTimeout = defaultNetworkTimeout;

  final Duration timeout;
  final String _baseUrl;
  final http.Client _client;
  final AppLogger _logger = AppLogger('ApiClient');

  Future<Object?> get(
    String path, {
    Map<String, String>? queryParameters,
    Map<String, String>? headers,
    Future<void>? abortTrigger,
  }) {
    return _request(
      'GET',
      path,
      queryParameters: queryParameters,
      headers: headers,
      abortTrigger: abortTrigger,
    );
  }

  Future<Object?> post(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    Map<String, String>? headers,
    Future<void>? abortTrigger,
  }) {
    return _request(
      'POST',
      path,
      queryParameters: queryParameters,
      body: body,
      headers: headers,
      abortTrigger: abortTrigger,
    );
  }

  Future<Object?> patch(
    String path, {
    Object? body,
    Map<String, String>? queryParameters,
    Map<String, String>? headers,
    Future<void>? abortTrigger,
  }) {
    return _request(
      'PATCH',
      path,
      queryParameters: queryParameters,
      body: body,
      headers: headers,
      abortTrigger: abortTrigger,
    );
  }

  Future<Object?> delete(
    String path, {
    Map<String, String>? queryParameters,
    Map<String, String>? headers,
    Future<void>? abortTrigger,
  }) {
    return _request(
      'DELETE',
      path,
      queryParameters: queryParameters,
      headers: headers,
      abortTrigger: abortTrigger,
    );
  }

  void close() {
    _client.close();
  }

  Future<Object?> _request(
    String method,
    String path, {
    Map<String, String>? queryParameters,
    Object? body,
    Map<String, String>? headers,
    Future<void>? abortTrigger,
  }) async {
    final uri = _resolveUri(path, queryParameters);
    final encodedBody = body == null ? null : utf8.encode(jsonEncode(body));
    final cancellation = RequestCancellation(timeout);

    final request = http.AbortableRequest(
      method,
      uri,
      abortTrigger: cancellation.abortTrigger,
    );
    request.followRedirects = false;
    request.headers['Accept'] = 'application/json';
    if (encodedBody != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
    }
    if (headers != null) {
      request.headers.addAll(headers);
    }
    if (encodedBody != null) {
      request.bodyBytes = encodedBody;
    }

    if (abortTrigger != null) {
      abortTrigger.then(
        (_) => cancellation.cancel(),
        onError: (Object _, StackTrace _) => cancellation.cancel(),
      );
    }
    cancellation.startTimer();

    final operation = _perform(request, cancellation);
    try {
      final result = await Future.any<Object?>([
        operation,
        cancellation.abortTrigger.then<Object?>((_) {
          throw cancellation.exception;
        }),
      ]);
      _logger.debug('$method ${uri.path} succeeded');
      return result;
    } on ApiException catch (error, stackTrace) {
      if (error.kind == ApiExceptionKind.cancelled) {
        _logger.debug('$method ${uri.path} cancelled');
      } else {
        final statusCode = error.statusCode;
        final statusSuffix = statusCode == null ? '' : ' (HTTP $statusCode)';
        _logger.warning(
          '$method ${uri.path} failed: ${error.kind.name}/${error.code}'
          '$statusSuffix',
          stackTrace: stackTrace,
        );
      }
      rethrow;
    } finally {
      cancellation.dispose();
    }
  }

  Future<Object?> _perform(
    http.AbortableRequest request,
    RequestCancellation cancellation,
  ) async {
    final http.StreamedResponse response;
    final List<int> bodyBytes;
    try {
      response = await _client.send(request);
      bodyBytes = await response.stream.toBytes();
    } on ApiException {
      rethrow;
    } on http.RequestAbortedException catch (error) {
      throw cancellation.exceptionFor(error);
    } on TimeoutException {
      throw cancellation.timeoutException;
    } on http.ClientException catch (error) {
      throw ApiException(
        kind: ApiExceptionKind.network,
        code: 'network',
        message: error.message,
      );
    } on Exception catch (error) {
      throw ApiException(
        kind: ApiExceptionKind.network,
        code: 'network',
        message: error.toString(),
      );
    }

    if (cancellation.isAborted) {
      throw cancellation.exception;
    }
    return ApiResponseDecoder.decode(response, bodyBytes);
  }

  Uri _resolveUri(String path, Map<String, String>? queryParameters) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$_baseUrl$normalizedPath');
    if (queryParameters == null || queryParameters.isEmpty) {
      return uri;
    }
    return uri.replace(queryParameters: queryParameters);
  }

  static String _normalizeBaseUrl(String baseUrl) {
    final trimmed = baseUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (trimmed.isEmpty || uri == null || uri.host.isEmpty) {
      throw ArgumentError.value(baseUrl, 'baseUrl', 'must be a valid URL');
    }
    return trimmed.replaceFirst(RegExp(r'/+$'), '');
  }
}
