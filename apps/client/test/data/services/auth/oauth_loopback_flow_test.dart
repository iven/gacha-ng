import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/auth/oauth_loopback_flow.dart';
import 'package:http/http.dart' as http;

void main() {
  test('returns the code from a GET /callback request and closes the server', () async {
    late Uri callbackUri;
    http.Response? callbackResponse;
    Uri? authorizationUri;
    final flow = OAuthLoopbackFlow(
      launcher: (uri) async {
        authorizationUri = uri;
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        callbackResponse = await http.get(
          redirectTo.replace(
            queryParameters: {'code': 'test-code', 'state': 'not-echoed'},
          ),
        );
        return true;
      },
    );

    final result = await flow.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
    );

    expect(result, isA<OAuthCallbackCode>());
    final codeResult = result as OAuthCallbackCode;
    expect(codeResult.code, 'test-code');
    expect(codeResult.callbackUri.queryParameters['code'], 'test-code');
    expect(authorizationUri, isNotNull);
    expect(
      authorizationUri!.queryParameters['redirect_to'],
      callbackUri.toString(),
    );
    expect(callbackUri.scheme, 'http');
    expect(callbackUri.host, '127.0.0.1');
    expect(callbackUri.path, '/callback');
    expect(callbackUri.port, greaterThan(0));

    expect(callbackResponse, isNotNull);
    expect(callbackResponse!.statusCode, 200);
    expect(callbackResponse!.headers['cache-control'], 'no-store');
    expect(callbackResponse!.headers['content-type'], contains('text/html'));
    expect(callbackResponse!.body, contains('Sign in complete'));
    expect(callbackResponse!.body, isNot(contains('test-code')));
    expect(callbackResponse!.body, isNot(contains('not-echoed')));
    await _expectPortReleased(callbackUri.port);
  });

  test('returns the provider error from an error callback without echoing it', () async {
    late Uri callbackUri;
    http.Response? callbackResponse;
    final flow = OAuthLoopbackFlow(
      launcher: (uri) async {
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        callbackResponse = await http.get(
          redirectTo.replace(
            queryParameters: {
              'error': 'access_denied',
              'error_description': 'secret-description',
              'state': 'secret-state',
            },
          ),
        );
        return true;
      },
    );

    final result = await flow.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
    );

    expect(result, isA<OAuthCallbackError>());
    final errorResult = result as OAuthCallbackError;
    expect(errorResult.errorCode, 'access_denied');
    expect(callbackResponse!.statusCode, 200);
    expect(callbackResponse!.headers['cache-control'], 'no-store');
    expect(callbackResponse!.body, isNot(contains('access_denied')));
    expect(callbackResponse!.body, isNot(contains('secret-description')));
    expect(callbackResponse!.body, isNot(contains('secret-state')));
    await _expectPortReleased(callbackUri.port);
  });

  test('returns timeout and closes the server when no callback arrives', () async {
    late Uri callbackUri;
    final flow = OAuthLoopbackFlow(
      launcher: (_) async => true,
      callbackTimeout: const Duration(milliseconds: 80),
    );

    final result = await flow.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
    );

    expect(result, isA<OAuthCallbackTimeout>());
    await _expectPortReleased(callbackUri.port);
  });

  test('closes the server when buildAuthorizationUrl throws', () async {
    late Uri callbackUri;
    final flow = OAuthLoopbackFlow(
      launcher: (_) async => fail('launcher must not be called'),
    );

    await expectLater(
      flow.run(
        buildAuthorizationUrl: (uri) {
          callbackUri = uri;
          throw StateError('build failed');
        },
      ),
      throwsA(isA<StateError>()),
    );

    await _expectPortReleased(callbackUri.port);
    final nextResult = await _runSuccessfulFlow();
    expect(nextResult, isA<OAuthCallbackCode>());
  });

  test('closes the server when the launcher returns false or throws', () async {
    late Uri callbackUri;
    final returnsFalse = OAuthLoopbackFlow(launcher: (_) async => false);
    await expectLater(
      returnsFalse.run(
        buildAuthorizationUrl: (uri) async {
          callbackUri = uri;
          return 'https://auth.example.test/authorize';
        },
      ),
      throwsA(isA<OAuthBrowserLaunchException>()),
    );
    await _expectPortReleased(callbackUri.port);

    final throwsError = OAuthLoopbackFlow(
      launcher: (_) async => throw StateError('launch failed'),
    );
    await expectLater(
      throwsError.run(
        buildAuthorizationUrl: (uri) async {
          callbackUri = uri;
          return 'https://auth.example.test/authorize';
        },
      ),
      throwsA(isA<OAuthBrowserLaunchException>()),
    );
    await _expectPortReleased(callbackUri.port);
  });

  test('returns 404 for other methods and paths, 400 for empty callbacks, then accepts a valid one', () async {
    http.Response? faviconResponse;
    http.Response? postResponse;
    http.Response? emptyResponse;
    http.Response? unrelatedQueryResponse;
    final flow = OAuthLoopbackFlow(
      launcher: (uri) async {
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        faviconResponse = await http.get(
          redirectTo.replace(path: '/favicon.ico'),
        );
        postResponse = await http.post(
          redirectTo.replace(queryParameters: {'code': 'post-code'}),
        );
        emptyResponse = await http.get(redirectTo);
        unrelatedQueryResponse = await http.get(
          redirectTo.replace(queryParameters: {'other': 'value'}),
        );
        final validResponse = await http.get(
          redirectTo.replace(queryParameters: {'code': 'final-code'}),
        );
        expect(validResponse.statusCode, 200);
        return true;
      },
    );

    final result = await flow.run(
      buildAuthorizationUrl: (uri) async =>
          'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}',
    );

    expect(faviconResponse!.statusCode, 404);
    expect(postResponse!.statusCode, 404);
    expect(emptyResponse!.statusCode, 400);
    expect(unrelatedQueryResponse!.statusCode, 400);
    expect(result, isA<OAuthCallbackCode>());
    expect((result as OAuthCallbackCode).code, 'final-code');
  });

  test('completes only once when a second valid callback arrives', () async {
    http.Response? secondResponse;
    final flow = OAuthLoopbackFlow(
      launcher: (uri) async {
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        final first = await http.get(
          redirectTo.replace(queryParameters: {'code': 'first-code'}),
        );
        expect(first.statusCode, 200);
        secondResponse = await http.get(
          redirectTo.replace(queryParameters: {'code': 'second-code'}),
        );
        return true;
      },
    );

    final result = await flow.run(
      buildAuthorizationUrl: (uri) async =>
          'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}',
    );

    expect(result, isA<OAuthCallbackCode>());
    expect((result as OAuthCallbackCode).code, 'first-code');
    expect(secondResponse!.statusCode, 404);
  });
}

Future<void> _expectPortReleased(int port) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  await server.close(force: true);
}

Future<OAuthCallbackResult> _runSuccessfulFlow() {
  final flow = OAuthLoopbackFlow(
    launcher: (uri) async {
      final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
      await http.get(
        redirectTo.replace(queryParameters: {'code': 'next-code'}),
      );
      return true;
    },
  );
  return flow.run(
    buildAuthorizationUrl: (uri) async =>
        'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}',
  );
}
