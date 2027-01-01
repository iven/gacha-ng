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
  const OAuthCallbackError({required this.callbackUri, this.errorCode});

  final Uri callbackUri;
  final String? errorCode;
}

final class OAuthCallbackTimeout extends OAuthCallbackResult {
  const OAuthCallbackTimeout();
}

class OAuthLoopbackFlow {
  OAuthLoopbackFlow({
    OAuthBrowserLauncher? launcher,
    this.callbackTimeout = defaultCallbackTimeout,
  }) : _launcher = launcher ?? _launchExternalBrowser;

  static const defaultCallbackTimeout = Duration(minutes: 5);

  static const _callbackPath = '/callback';

  static const _callbackSuccessHtml =
      '<!doctype html><html><head><meta charset="utf-8">'
      '<title>Gacha</title></head><body>'
      '<p>Sign in complete. You can close this window and return to Gacha.</p>'
      '</body></html>';

  static const _callbackErrorHtml =
      '<!doctype html><html><head><meta charset="utf-8">'
      '<title>Gacha</title></head><body>'
      '<p>Sign in was not completed. You can close this window and return to '
      'Gacha.</p></body></html>';

  final OAuthBrowserLauncher _launcher;
  final Duration callbackTimeout;

  static Future<bool> _launchExternalBrowser(Uri authorizationUri) {
    return launchUrl(authorizationUri, mode: LaunchMode.externalApplication);
  }

  Future<OAuthCallbackResult> run({
    required Future<String> Function(Uri callbackUri) buildAuthorizationUrl,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final callbackUri = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: _callbackPath,
    );
    final completer = Completer<OAuthCallbackResult>();
    var completed = false;

    server.listen((request) async {
      if (completed) {
        await _respond(
          request,
          statusCode: HttpStatus.notFound,
          body: 'Not found',
          contentType: 'text/plain; charset=utf-8',
        );
        return;
      }
      if (request.method != 'GET' || request.uri.path != _callbackPath) {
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

      completed = true;
      final OAuthCallbackResult result;
      final String body;
      if (errorCode != null) {
        result = OAuthCallbackError(
          callbackUri: request.uri,
          errorCode: errorCode,
        );
        body = _callbackErrorHtml;
      } else {
        result = OAuthCallbackCode(code: code!, callbackUri: request.uri);
        body = _callbackSuccessHtml;
      }
      await _respond(
        request,
        statusCode: HttpStatus.ok,
        body: body,
        contentType: 'text/html; charset=utf-8',
      );
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    });

    try {
      final authorizationUrl = await buildAuthorizationUrl(callbackUri);
      final bool launched;
      try {
        launched = await _launcher(Uri.parse(authorizationUrl));
      } on OAuthBrowserLaunchException {
        rethrow;
      } catch (error, stackTrace) {
        Error.throwWithStackTrace(
          const OAuthBrowserLaunchException(),
          stackTrace,
        );
      }
      if (!launched) {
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
