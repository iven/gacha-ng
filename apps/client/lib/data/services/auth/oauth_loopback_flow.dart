import 'dart:async';
import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

typedef OAuthBrowserLauncher = Future<bool> Function(Uri authorizationUri);

class OAuthBrowserLaunchException implements Exception {
  const OAuthBrowserLaunchException();

  @override
  String toString() => 'OAuthBrowserLaunchException';
}

sealed class OAuthCallbackResult {
  const OAuthCallbackResult();
}

final class OAuthCallbackCode extends OAuthCallbackResult {
  const OAuthCallbackCode({required this.code, required this.callbackUri});

  final String code;
  final Uri callbackUri;
}

final class OAuthCallbackError extends OAuthCallbackResult {
  const OAuthCallbackError({this.errorCode});

  final String? errorCode;
}

final class OAuthCallbackTimeout extends OAuthCallbackResult {
  const OAuthCallbackTimeout();
}

final class OAuthCallbackCancelled extends OAuthCallbackResult {
  const OAuthCallbackCancelled();
}

class OAuthLoopbackFlow {
  OAuthLoopbackFlow({
    OAuthBrowserLauncher? launcher,
    this.callbackTimeout = defaultCallbackTimeout,
  }) : _launcher = launcher ?? _launchExternalBrowser;

  /// Fallback limit for an abandoned browser wait. Users can cancel earlier;
  /// this bounds a listener whose app lost control of the flow. VS Code and
  /// several loopback OAuth implementations use the same five-minute default.
  static const defaultCallbackTimeout = Duration(minutes: 5);

  static const _callbackPath = '/callback';

  static String _callbackPage(String message) {
    return '<!doctype html><html><head><meta charset="utf-8">'
        '<title>Gacha</title></head><body>'
        '<p>$message</p>'
        '</body></html>';
  }

  final OAuthBrowserLauncher _launcher;
  final Duration callbackTimeout;

  static Future<bool> _launchExternalBrowser(Uri authorizationUri) {
    return launchUrl(authorizationUri, mode: LaunchMode.externalApplication);
  }

  Future<OAuthCallbackResult> run({
    required Future<String> Function(Uri callbackUri) buildAuthorizationUrl,
    Future<void>? cancelSignal,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final callbackUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: _callbackPath,
    );
    final completer = Completer<OAuthCallbackResult>();
    final cancellation = Completer<void>();
    var callbackAccepted = false;

    void cancel() {
      if (callbackAccepted) {
        return;
      }
      callbackAccepted = true;
      cancellation.complete();
      completer.complete(const OAuthCallbackCancelled());
    }

    final signal = cancelSignal;
    if (signal != null) {
      unawaited(signal.then((_) => cancel()));
    }

    Future<T?> unlessCancelled<T>(Future<T> operation) {
      return Future.any<T?>([
        operation,
        cancellation.future.then<T?>((_) => null),
      ]);
    }

    server.listen((request) async {
      if (callbackAccepted ||
          request.method != 'GET' ||
          request.uri.path != _callbackPath) {
        await _respond(
          request,
          statusCode: HttpStatus.notFound,
          body: 'Not found',
          contentType: 'text/plain; charset=utf-8',
        );
        return;
      }

      final parameters = request.uri.queryParameters;
      final errorCode = parameters['error'];
      final code = parameters['code'];
      if (errorCode == null && (code == null || code.isEmpty)) {
        await _respond(
          request,
          statusCode: HttpStatus.badRequest,
          body: 'Bad request',
          contentType: 'text/plain; charset=utf-8',
        );
        return;
      }

      callbackAccepted = true;
      final OAuthCallbackResult result;
      final String body;
      if (errorCode != null) {
        result = OAuthCallbackError(errorCode: errorCode);
        body = _callbackPage(
          'Sign in was not completed. You can close this window and return to '
          'Gacha.',
        );
      } else {
        result = OAuthCallbackCode(code: code!, callbackUri: request.uri);
        body = _callbackPage(
          'Sign in complete. You can close this window and return to Gacha.',
        );
      }
      await _respond(
        request,
        statusCode: HttpStatus.ok,
        body: body,
        contentType: 'text/html; charset=utf-8',
      );
      completer.complete(result);
    });

    try {
      final String? authorizationUrl;
      try {
        authorizationUrl = await unlessCancelled(
          buildAuthorizationUrl(callbackUri),
        );
      } catch (error, stackTrace) {
        if (completer.isCompleted) {
          return await completer.future;
        }
        Error.throwWithStackTrace(error, stackTrace);
      }
      if (authorizationUrl == null) {
        return await completer.future;
      }

      final bool? launched;
      try {
        launched = await unlessCancelled(
          _launcher(Uri.parse(authorizationUrl)),
        );
      } on OAuthBrowserLaunchException {
        if (completer.isCompleted) {
          return await completer.future;
        }
        rethrow;
      } catch (error, stackTrace) {
        if (completer.isCompleted) {
          return await completer.future;
        }
        Error.throwWithStackTrace(
          const OAuthBrowserLaunchException(),
          stackTrace,
        );
      }
      if (launched == null) {
        return await completer.future;
      }
      if (!launched) {
        if (completer.isCompleted) {
          return await completer.future;
        }
        throw const OAuthBrowserLaunchException();
      }

      return await completer.future.timeout(
        callbackTimeout,
        onTimeout: () => const OAuthCallbackTimeout(),
      );
    } finally {
      await server.close(force: true);
    }
  }

  Future<void> _respond(
    HttpRequest request, {
    required int statusCode,
    required String body,
    required String contentType,
  }) async {
    try {
      request.response.statusCode = statusCode;
      request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      request.response.headers.set(HttpHeaders.contentTypeHeader, contentType);
      request.response.write(body);
      await request.response.close();
    } catch (_) {
      // The browser may have disconnected before the response was written.
    }
  }
}
