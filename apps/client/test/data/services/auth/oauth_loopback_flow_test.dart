import 'dart:async';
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

  test('returns cancelled immediately and closes the server when cancelled while waiting', () async {
    late Uri callbackUri;
    final launched = Completer<void>();
    final cancel = Completer<void>();
    final flow = OAuthLoopbackFlow(
      launcher: (_) async {
        launched.complete();
        return true;
      },
    );

    final resultFuture = flow.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
      cancelSignal: cancel.future,
    );
    await launched.future.timeout(const Duration(seconds: 2));
    cancel.complete();

    final result = await resultFuture.timeout(const Duration(seconds: 2));

    expect(result, isA<OAuthCallbackCancelled>());
    await _expectPortReleased(callbackUri.port);
    await expectLater(
      http.get(callbackUri.replace(queryParameters: {'code': 'late-code'})),
      throwsA(anyOf(isA<SocketException>(), isA<http.ClientException>())),
    );
  });

  test('returns cancelled without launching the browser when cancelled while building the URL', () async {
    late Uri callbackUri;
    final buildStarted = Completer<void>();
    final releaseBuild = Completer<void>();
    final cancel = Completer<void>();
    final flow = OAuthLoopbackFlow(
      launcher: (_) async => fail('launcher must not be called'),
    );

    final resultFuture = flow.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        buildStarted.complete();
        await releaseBuild.future;
        return 'https://auth.example.test/authorize';
      },
      cancelSignal: cancel.future,
    );
    await buildStarted.future.timeout(const Duration(seconds: 2));
    cancel.complete();

    final result = await resultFuture.timeout(const Duration(seconds: 2));

    expect(result, isA<OAuthCallbackCancelled>());
    await _expectPortReleased(callbackUri.port);
    releaseBuild.completeError(StateError('late build failure'));
    await Future<void>.delayed(Duration.zero);
  });

  test(
    'returns cancelled without waiting for a pending browser launch',
    () async {
      late Uri callbackUri;
      final launchStarted = Completer<void>();
      final releaseLaunch = Completer<void>();
      final cancel = Completer<void>();
      final flow = OAuthLoopbackFlow(
        launcher: (_) async {
          launchStarted.complete();
          await releaseLaunch.future;
          return true;
        },
      );

      final resultFuture = flow.run(
        buildAuthorizationUrl: (uri) async {
          callbackUri = uri;
          return 'https://auth.example.test/authorize';
        },
        cancelSignal: cancel.future,
      );
      await launchStarted.future.timeout(const Duration(seconds: 2));
      cancel.complete();

      final result = await resultFuture.timeout(const Duration(seconds: 2));

      expect(result, isA<OAuthCallbackCancelled>());
      await _expectPortReleased(callbackUri.port);
      releaseLaunch.completeError(StateError('late launch failure'));
      await Future<void>.delayed(Duration.zero);
    },
  );

  test('keeps an accepted callback result when cancelled afterwards', () async {
    final cancel = Completer<void>();
    final flow = OAuthLoopbackFlow(
      launcher: (uri) async {
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        final response = await http.get(
          redirectTo.replace(queryParameters: {'code': 'accepted-code'}),
        );
        expect(response.statusCode, 200);
        cancel.complete();
        return true;
      },
    );

    final result = await flow.run(
      buildAuthorizationUrl: (uri) async =>
          'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}',
      cancelSignal: cancel.future,
    );

    expect(result, isA<OAuthCallbackCode>());
    expect((result as OAuthCallbackCode).code, 'accepted-code');
  });

  test('keeps an accepted callback result when the launcher fails afterwards', () async {
    late Uri callbackUri;
    final returnsFalse = OAuthLoopbackFlow(
      launcher: (uri) async {
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        final response = await http.get(
          redirectTo.replace(queryParameters: {'code': 'accepted-code'}),
        );
        expect(response.statusCode, 200);
        return false;
      },
    );

    final falseResult = await returnsFalse.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
    );
    expect(falseResult, isA<OAuthCallbackCode>());
    expect((falseResult as OAuthCallbackCode).code, 'accepted-code');
    await _expectPortReleased(callbackUri.port);

    final throwsError = OAuthLoopbackFlow(
      launcher: (uri) async {
        final redirectTo = Uri.parse(uri.queryParameters['redirect_to']!);
        final response = await http.get(
          redirectTo.replace(queryParameters: {'code': 'throwing-code'}),
        );
        expect(response.statusCode, 200);
        throw StateError('late launch failure');
      },
    );

    final errorResult = await throwsError.run(
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
    );
    expect(errorResult, isA<OAuthCallbackCode>());
    expect((errorResult as OAuthCallbackCode).code, 'throwing-code');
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
    late Uri callbackUri;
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
      buildAuthorizationUrl: (uri) async {
        callbackUri = uri;
        return 'https://auth.example.test/authorize?redirect_to=${Uri.encodeQueryComponent(uri.toString())}';
      },
    );

    expect(result, isA<OAuthCallbackCode>());
    expect((result as OAuthCallbackCode).code, 'first-code');
    expect(secondResponse!.statusCode, 404);
    await _expectPortReleased(callbackUri.port);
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
