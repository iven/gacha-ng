enum ApiExceptionKind { server, network, timeout, cancelled, response }

class ApiException implements Exception {
  const ApiException({
    required this.kind,
    required this.code,
    required this.message,
    this.statusCode,
    this.retryAfter,
  });

  final ApiExceptionKind kind;
  final String code;
  final String message;
  final int? statusCode;
  final Duration? retryAfter;

  @override
  String toString() => 'ApiException(${kind.name}, $code): $message';
}
