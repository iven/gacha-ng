import 'dart:async';

import 'package:http/http.dart' as http;

import 'api_exception.dart';

enum _AbortReason { cancelled, timeout }

class RequestCancellation {
  RequestCancellation(this.timeout);

  final Duration timeout;
  final Completer<void> _abort = Completer<void>();
  _AbortReason? _reason;
  Timer? _timer;
  bool _disposed = false;

  Future<void> get abortTrigger => _abort.future;

  bool get isAborted => _reason != null;

  ApiException get timeoutException => ApiException(
    kind: ApiExceptionKind.timeout,
    code: 'timeout',
    message: 'Request timed out after ${timeout.inMilliseconds} ms',
  );

  ApiException get exception {
    return switch (_reason!) {
      _AbortReason.timeout => timeoutException,
      _AbortReason.cancelled => const ApiException(
        kind: ApiExceptionKind.cancelled,
        code: 'cancelled',
        message: 'Request cancelled',
      ),
    };
  }

  ApiException exceptionFor(http.RequestAbortedException error) {
    if (isAborted) {
      return exception;
    }
    return ApiException(
      kind: ApiExceptionKind.network,
      code: 'network',
      message: error.message,
    );
  }

  void startTimer() {
    _timer = Timer(timeout, () => _abortWith(_AbortReason.timeout));
  }

  void cancel() {
    _abortWith(_AbortReason.cancelled);
  }

  void _abortWith(_AbortReason reason) {
    if (_disposed || _reason != null) {
      return;
    }
    _reason = reason;
    if (!_abort.isCompleted) {
      _abort.complete();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
