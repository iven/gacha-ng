import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/data/services/auth/oauth_loopback_flow.dart';
import 'package:gacha/data/services/auth/supabase_auth_service.dart';
import 'package:gacha/data/services/auth/supabase_auth_storage.dart';
import 'package:gacha/data/services/storage/key_value_store.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logging/logging.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show GoTrueClient;

const _authUrl = 'https://auth.example.test';

void main() {
  group('restore', () {
    test('starts signed out when no session is stored', () async {
      final harness = await _createHarness();

      expect(harness.service.isSignedIn, isFalse);
      expect(harness.client.currentSession, isNull);
      expect(harness.backend.requests, isEmpty);
      expect(harness.store.sessionWrites(), 0);
    });

    test('starts signed out when reading stored session fails', () async {
      final store = _MemoryKeyValueStore({'auth.session': 'stored'})
        ..failReads = true;
      final harness = await _createHarness(store: store);

      expect(harness.service.isSignedIn, isFalse);
      expect(harness.client.currentSession, isNull);
      expect(harness.store.sessionWrites(), 0);
    });

    test('restores a valid stored session without writing', () async {
      final token = _accessToken(expiresIn: const Duration(hours: 1));
      final stored = jsonEncode(_sessionJson(accessToken: token));
      final harness = await _createHarness(
        storedValues: {'auth.session': stored},
      );
      final notifications = _NotificationRecorder(harness.service);
      addTearDown(notifications.dispose);

      expect(harness.service.isSignedIn, isTrue);
      expect(harness.client.currentSession?.accessToken, token);
      expect(harness.store.sessionWrites(), 0);
      expect(harness.backend.requests, isEmpty);

      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notifications.values, isEmpty);
    });

    test('removes an invalid stored session and starts signed out', () async {
      final harness = await _createHarness(
        storedValues: {'auth.session': 'not-json'},
      );

      expect(harness.service.isSignedIn, isFalse);
      expect(harness.client.currentSession, isNull);
      expect(harness.store.values.containsKey('auth.session'), isFalse);
      expect(harness.store.sessionWrites(), 0);
    });

    test('refreshes an expired stored session in the background', () async {
      final expiredToken = _accessToken(expiresIn: const Duration(hours: -1));
      final refreshedToken = _accessToken(expiresIn: const Duration(hours: 1));
      final backend = _TestBackend(
        refreshSession: _sessionJson(
          accessToken: refreshedToken,
          refreshToken: 'refresh-token-2',
        ),
      );
      final stored = jsonEncode(_sessionJson(accessToken: expiredToken));
      final harness = await _createHarness(
        backend: backend,
        storedValues: {'auth.session': stored},
        autoRefreshToken: true,
      );
      final notifications = _NotificationRecorder(harness.service);
      addTearDown(notifications.dispose);

      expect(harness.service.isSignedIn, isTrue);

      await _waitUntil(
        () =>
            harness.store.values['auth.session']?.contains(refreshedToken) ??
            false,
      );

      expect(harness.client.currentSession?.accessToken, refreshedToken);
      expect(harness.store.sessionWrites(), 1);
      expect(notifications.values, isEmpty);
      expect(backend.refreshRequests, 1);
    });

    test('signs out cleanly when an expired session cannot refresh', () async {
      final expiredToken = _accessToken(expiresIn: const Duration(hours: -1));
      final stored = jsonEncode(_sessionJson(accessToken: expiredToken));
      final harness = await _createHarness(
        storedValues: {'auth.session': stored},
      );

      await _waitUntil(
        () =>
            !harness.service.isSignedIn &&
            !harness.store.values.containsKey('auth.session'),
      );

      expect(harness.client.currentSession, isNull);
      expect(harness.store.sessionWrites(), 0);
    });
  });

  group('sign in', () {
    for (final provider in SignInProvider.values) {
      test(
        'signs in with ${provider.name} and writes the session once',
        () async {
          final token = _accessToken(expiresIn: const Duration(hours: 1));
          final backend = _TestBackend(
            tokenSession: _sessionJson(accessToken: token),
          );
          Uri? authorizationUri;
          final harness = await _createHarness(
            backend: backend,
            launcher: _codeLauncher(
              onAuthorization: (uri) => authorizationUri = uri,
            ),
          );
          final notifications = _NotificationRecorder(harness.service);
          addTearDown(notifications.dispose);

          await harness.service.signIn(provider);

          expect(authorizationUri, isNotNull);
          expect(authorizationUri!.queryParameters['provider'], provider.name);
          expect(
            authorizationUri!.queryParameters['redirect_to'],
            startsWith('http://127.0.0.1:'),
          );
          expect(backend.tokenRequests, 1);
          expect(harness.client.currentSession?.accessToken, token);
          expect(harness.service.isSignedIn, isTrue);
          expect(notifications.values, [true]);
          expect(harness.store.sessionWrites(), 1);
          expect(harness.store.values['auth.session'], contains(token));
          expect(
            harness.store.values.keys.where((key) => key.contains('verifier')),
            isEmpty,
          );
        },
      );
    }

    test(
      'does not report signed in or notify before the session write completes',
      () async {
        final token = _accessToken(expiresIn: const Duration(hours: 1));
        final backend = _TestBackend(
          tokenSession: _sessionJson(accessToken: token),
        );
        final store = _MemoryKeyValueStore()
          ..sessionWriteStarted = Completer<void>()
          ..sessionWriteRelease = Completer<void>();
        final harness = await _createHarness(backend: backend, store: store);
        final notifications = _NotificationRecorder(harness.service);
        addTearDown(notifications.dispose);

        final signIn = harness.service.signIn(SignInProvider.google);
        await store.sessionWriteStarted!.future.timeout(
          const Duration(seconds: 2),
        );

        expect(harness.client.currentSession, isNotNull);
        expect(harness.service.isSignedIn, isFalse);
        expect(notifications.values, isEmpty);
        expect(store.sessionWrites(), 0);

        store.sessionWriteRelease!.complete();
        await signIn;

        expect(harness.service.isSignedIn, isTrue);
        expect(notifications.values, [true]);
        expect(store.sessionWrites(), 1);
      },
    );

    test(
      'keeps signed out and ignores logout failures when session write fails',
      () async {
        final token = _accessToken(expiresIn: const Duration(hours: 1));
        final backend = _TestBackend(
          tokenSession: _sessionJson(accessToken: token),
          logoutError: http.ClientException('offline'),
        );
        final store = _MemoryKeyValueStore()
          ..sessionWriteError = StateError('secure storage unavailable');
        final harness = await _createHarness(backend: backend, store: store);
        final notifications = _NotificationRecorder(harness.service);
        addTearDown(notifications.dispose);

        await expectLater(
          harness.service.signIn(SignInProvider.google),
          throwsA(
            isA<AuthFailure>().having(
              (failure) => failure.kind,
              'kind',
              AuthFailureKind.secureStorageFailed,
            ),
          ),
        );

        expect(harness.service.isSignedIn, isFalse);
        expect(harness.client.currentSession, isNull);
        expect(notifications.values, isEmpty);
        expect(harness.store.sessionWrites(), 0);
        expect(harness.store.values.containsKey('auth.session'), isFalse);

        await _waitUntil(() => backend.logoutRequests == 1);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(harness.service.isSignedIn, isFalse);
        expect(notifications.values, isEmpty);
      },
    );

    test('maps a provider error callback to providerError', () async {
      final backend = _TestBackend();
      final harness = await _createHarness(
        backend: backend,
        launcher: _errorLauncher('access_denied'),
      );

      await _expectSignInFailure(
        harness.service,
        AuthFailureKind.providerError,
      );
      expect(harness.service.isSignedIn, isFalse);
      expect(backend.tokenRequests, 0);
      expect(harness.store.sessionWrites(), 0);
    });

    test('maps callback timeout to callbackTimeout', () async {
      final harness = await _createHarness(
        launcher: (_) async => true,
        callbackTimeout: const Duration(milliseconds: 50),
      );

      await _expectSignInFailure(
        harness.service,
        AuthFailureKind.callbackTimeout,
      );
      expect(harness.service.isSignedIn, isFalse);
      expect(harness.store.sessionWrites(), 0);
    });

    test(
      'cancels a pending sign in without failing or exchanging the session',
      () async {
        final launched = Completer<void>();
        Uri? callbackUri;
        final backend = _TestBackend();
        final harness = await _createHarness(
          backend: backend,
          launcher: (authorizationUri) async {
            callbackUri = Uri.parse(
              authorizationUri.queryParameters['redirect_to']!,
            );
            launched.complete();
            return true;
          },
        );
        final notifications = _NotificationRecorder(harness.service);
        addTearDown(notifications.dispose);

        final signIn = harness.service.signIn(SignInProvider.google);
        await launched.future.timeout(const Duration(seconds: 2));
        harness.service.cancelSignIn();
        await signIn.timeout(const Duration(seconds: 2));

        expect(harness.service.isSignedIn, isFalse);
        expect(backend.tokenRequests, 0);
        expect(harness.store.sessionWrites(), 0);
        expect(notifications.values, isEmpty);
        await _expectPortReleased(callbackUri!.port);
      },
    );

    test(
      'ignores cancel when idle and allows signing in again after cancel',
      () async {
        final firstLaunched = Completer<void>();
        var launcherCalls = 0;
        final backend = _TestBackend();
        final harness = await _createHarness(
          backend: backend,
          launcher: (authorizationUri) async {
            launcherCalls++;
            if (launcherCalls == 1) {
              firstLaunched.complete();
              return true;
            }
            final redirectTo = Uri.parse(
              authorizationUri.queryParameters['redirect_to']!,
            );
            final response = await http.get(
              redirectTo.replace(queryParameters: {'code': 'retry-code'}),
            );
            return response.statusCode == 200;
          },
        );

        harness.service.cancelSignIn();
        final firstSignIn = harness.service.signIn(SignInProvider.google);
        await firstLaunched.future.timeout(const Duration(seconds: 2));
        harness.service.cancelSignIn();
        await firstSignIn.timeout(const Duration(seconds: 2));
        expect(harness.service.isSignedIn, isFalse);

        await harness.service.signIn(SignInProvider.github);

        expect(harness.service.isSignedIn, isTrue);
        expect(backend.tokenRequests, 1);
        expect(harness.store.sessionWrites(), 1);
      },
    );

    test('maps launcher failure to browserLaunchFailed', () async {
      final returnsFalse = await _createHarness(launcher: (_) async => false);
      await _expectSignInFailure(
        returnsFalse.service,
        AuthFailureKind.browserLaunchFailed,
      );
      expect(returnsFalse.store.sessionWrites(), 0);

      final throwsError = await _createHarness(
        launcher: (_) async => throw StateError('launch failed'),
      );
      await _expectSignInFailure(
        throwsError.service,
        AuthFailureKind.browserLaunchFailed,
      );
      expect(throwsError.store.sessionWrites(), 0);
    });

    test('maps exchange error and timeout to sessionExchangeFailed', () async {
      final rejected = _TestBackend(tokenStatus: 400);
      final rejectedHarness = await _createHarness(
        backend: rejected,
        launcher: _codeLauncher(),
      );
      await _expectSignInFailure(
        rejectedHarness.service,
        AuthFailureKind.sessionExchangeFailed,
      );
      expect(rejectedHarness.service.isSignedIn, isFalse);
      expect(rejectedHarness.store.sessionWrites(), 0);

      final timedOut = _TestBackend(
        tokenError: TimeoutException('token timeout'),
      );
      final timedOutHarness = await _createHarness(
        backend: timedOut,
        launcher: _codeLauncher(),
      );
      await _expectSignInFailure(
        timedOutHarness.service,
        AuthFailureKind.sessionExchangeFailed,
      );
      expect(timedOutHarness.service.isSignedIn, isFalse);
      expect(timedOutHarness.store.sessionWrites(), 0);
    });

    test('maps a PKCE storage write failure to secureStorageFailed', () async {
      final backend = _TestBackend();
      final store = _MemoryKeyValueStore()..failWrites = true;
      var launcherCalled = false;
      final harness = await _createHarness(
        backend: backend,
        store: store,
        launcher: (uri) async {
          launcherCalled = true;
          return true;
        },
      );

      await _expectSignInFailure(
        harness.service,
        AuthFailureKind.secureStorageFailed,
      );
      expect(launcherCalled, isFalse);
      expect(backend.requests, isEmpty);
      expect(harness.service.isSignedIn, isFalse);
      expect(harness.store.sessionWrites(), 0);
    });
  });

  group('sign out', () {
    test('clears signed in state, stored session and logs out', () async {
      final token = _accessToken(expiresIn: const Duration(hours: 1));
      final stored = jsonEncode(_sessionJson(accessToken: token));
      final harness = await _createHarness(
        storedValues: {'auth.session': stored},
      );
      final notifications = _NotificationRecorder(harness.service);
      addTearDown(notifications.dispose);
      expect(harness.service.isSignedIn, isTrue);

      await harness.service.signOut();

      expect(harness.service.isSignedIn, isFalse);
      expect(harness.client.currentSession, isNull);
      expect(harness.store.values.containsKey('auth.session'), isFalse);
      expect(harness.store.deletedKeys, contains('auth.session'));
      expect(harness.backend.logoutRequests, 1);
      expect(notifications.values, [false]);
    });

    test('clears the local session when the logout request fails', () async {
      final token = _accessToken(expiresIn: const Duration(hours: 1));
      final stored = jsonEncode(_sessionJson(accessToken: token));
      final backend = _TestBackend(
        logoutError: http.ClientException('offline'),
      );
      final harness = await _createHarness(
        backend: backend,
        storedValues: {'auth.session': stored},
      );

      await harness.service.signOut();

      expect(harness.service.isSignedIn, isFalse);
      expect(harness.client.currentSession, isNull);
      expect(harness.store.values.containsKey('auth.session'), isFalse);
      expect(backend.logoutRequests, 1);
    });
  });

  group('auth state changes', () {
    test(
      'clears signed in state and stored session when refresh token is invalid',
      () async {
        final expiredToken = _accessToken(expiresIn: const Duration(hours: -1));
        final backend = _TestBackend(
          refreshStatus: 400,
          refreshErrorBody: {
            'error_code': 'invalid_grant',
            'msg': 'Invalid Refresh Token',
          },
        );
        final stored = jsonEncode(_sessionJson(accessToken: expiredToken));
        final harness = await _createHarness(
          backend: backend,
          storedValues: {'auth.session': stored},
          autoRefreshToken: true,
        );
        final notifications = _NotificationRecorder(harness.service);
        addTearDown(notifications.dispose);

        await _waitUntil(
          () =>
              !harness.service.isSignedIn &&
              !harness.store.values.containsKey('auth.session'),
        );

        expect(harness.client.currentSession, isNull);
        expect(notifications.values, [false]);
        expect(harness.store.deletedKeys, contains('auth.session'));
        expect(harness.store.sessionWrites(), 0);
      },
    );

    test('persists refreshed sessions without notifying repeatedly', () async {
      final originalToken = _accessToken(expiresIn: const Duration(hours: 1));
      final refreshedToken = _accessToken(expiresIn: const Duration(hours: 2));
      final refreshedAgainToken = _accessToken(
        expiresIn: const Duration(hours: 3),
      );
      final backend = _TestBackend(
        refreshSession: _sessionJson(
          accessToken: refreshedToken,
          refreshToken: 'refresh-token-2',
        ),
      );
      final stored = jsonEncode(_sessionJson(accessToken: originalToken));
      final harness = await _createHarness(
        backend: backend,
        storedValues: {'auth.session': stored},
      );
      final notifications = _NotificationRecorder(harness.service);
      addTearDown(notifications.dispose);

      await harness.client.refreshSession();
      await _waitUntil(() => harness.store.sessionWrites() == 1);

      expect(harness.store.values['auth.session'], contains(refreshedToken));
      expect(harness.service.isSignedIn, isTrue);
      expect(notifications.values, isEmpty);

      backend.refreshSession = _sessionJson(
        accessToken: refreshedAgainToken,
        refreshToken: 'refresh-token-3',
      );
      await harness.client.refreshSession();
      await _waitUntil(() => harness.store.sessionWrites() == 2);

      expect(
        harness.store.values['auth.session'],
        contains(refreshedAgainToken),
      );
      expect(harness.service.isSignedIn, isTrue);
      expect(notifications.values, isEmpty);
    });

    test(
      'keeps signed in and logs a warning when background persistence fails',
      () async {
        final originalToken = _accessToken(expiresIn: const Duration(hours: 1));
        final refreshedToken = _accessToken(
          expiresIn: const Duration(hours: 2),
        );
        final backend = _TestBackend(
          refreshSession: _sessionJson(
            accessToken: refreshedToken,
            refreshToken: 'refresh-token-2',
          ),
        );
        final stored = jsonEncode(_sessionJson(accessToken: originalToken));
        final harness = await _createHarness(
          backend: backend,
          storedValues: {'auth.session': stored},
        );
        final notifications = _NotificationRecorder(harness.service);
        addTearDown(notifications.dispose);
        final warnings = <LogRecord>[];
        final originalLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final subscription = Logger.root.onRecord.listen(warnings.add);
        addTearDown(() async {
          await subscription.cancel();
          Logger.root.level = originalLevel;
        });
        final persistAttempted = Completer<void>();
        harness.store.onWriteAttempt = (key) {
          if (key == 'auth.session' && !persistAttempted.isCompleted) {
            persistAttempted.complete();
          }
        };
        harness.store.sessionWriteError = StateError('disk full');

        await harness.client.refreshSession();
        await persistAttempted.future.timeout(const Duration(seconds: 2));
        await _waitUntil(
          () => warnings.any(
            (record) =>
                record.message.contains('Failed to persist session update'),
          ),
        );

        expect(harness.service.isSignedIn, isTrue);
        expect(harness.client.currentSession?.accessToken, refreshedToken);
        expect(notifications.values, isEmpty);
        expect(harness.store.sessionWrites(), 0);
        expect(
          warnings.map((record) => record.message).join(' '),
          isNot(contains('disk full')),
        );
      },
    );

    test('logs stream errors and keeps the signed in state', () async {
      final token = _accessToken(expiresIn: const Duration(hours: 1));
      final stored = jsonEncode(_sessionJson(accessToken: token));
      final harness = await _createHarness(
        storedValues: {'auth.session': stored},
      );
      final notifications = _NotificationRecorder(harness.service);
      addTearDown(notifications.dispose);
      final warnings = <LogRecord>[];
      final originalLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final subscription = Logger.root.onRecord.listen(warnings.add);
      addTearDown(() async {
        await subscription.cancel();
        Logger.root.level = originalLevel;
      });

      await expectLater(
        harness.client.recoverSession('not-json'),
        throwsA(isA<FormatException>()),
      );
      await _waitUntil(
        () => warnings.any(
          (record) => record.message.contains('Auth state change error'),
        ),
      );

      expect(harness.service.isSignedIn, isTrue);
      expect(harness.client.currentSession?.accessToken, token);
      expect(notifications.values, isEmpty);
    });

    test(
      'does not log tokens or session data during sign in and refresh',
      () async {
        final originalDebugPrint = debugPrint;
        final originalLevel = Logger.root.level;
        final outputs = <String>[];
        debugPrint = (String? message, {int? wrapWidth}) {
          outputs.add(message ?? '');
        };
        addTearDown(() {
          debugPrint = originalDebugPrint;
          Logger.root.level = originalLevel;
        });

        final token = _accessToken(expiresIn: const Duration(hours: 1));
        final refreshedToken = _accessToken(
          expiresIn: const Duration(hours: 2),
        );
        const refreshToken = 'secret-refresh-token';
        const refreshedRefreshToken = 'secret-refresh-token-2';
        final backend = _TestBackend(
          tokenSession: _sessionJson(
            accessToken: token,
            refreshToken: refreshToken,
          ),
          refreshSession: _sessionJson(
            accessToken: refreshedToken,
            refreshToken: refreshedRefreshToken,
          ),
        );
        configureAppLogging(debugMode: false);
        Logger.root.level = Level.ALL;
        final harness = await _createHarness(
          backend: backend,
          launcher: _codeLauncher(code: 'secret-auth-code'),
        );

        await harness.service.signIn(SignInProvider.google);
        await harness.client.refreshSession();
        await _waitUntil(() => harness.store.sessionWrites() == 2);
        await Future<void>.delayed(const Duration(milliseconds: 10));

        final combined = outputs.join('\n');
        expect(combined, isNot(contains(token)));
        expect(combined, isNot(contains(refreshedToken)));
        expect(combined, isNot(contains(refreshToken)));
        expect(combined, isNot(contains(refreshedRefreshToken)));
        expect(combined, isNot(contains('secret-auth-code')));
        expect(combined, isNot(contains('Saving session')));
      },
    );
  });
}

Future<_Harness> _createHarness({
  _TestBackend? backend,
  _MemoryKeyValueStore? store,
  Map<String, String> storedValues = const {},
  OAuthBrowserLauncher? launcher,
  Duration callbackTimeout = const Duration(seconds: 5),
  bool autoRefreshToken = false,
}) async {
  final storage = store ?? _MemoryKeyValueStore();
  for (final entry in storedValues.entries) {
    storage.values[entry.key] = entry.value;
  }
  final api = backend ?? _TestBackend();
  final sessionStorage = SecureSessionStorage(storage);
  final pkceStorage = SecurePkceAsyncStorage(storage);
  final client = GoTrueClient(
    url: _authUrl,
    httpClient: api.client,
    asyncStorage: pkceStorage,
    autoRefreshToken: autoRefreshToken,
  );
  if (autoRefreshToken) {
    client.stopAutoRefresh();
  }
  final flow = OAuthLoopbackFlow(
    launcher: launcher ?? _codeLauncher(),
    callbackTimeout: callbackTimeout,
  );
  final service = await SupabaseAuthService.restore(
    client: client,
    sessionStorage: sessionStorage,
    oauthFlow: flow,
  );
  addTearDown(() {
    service.dispose();
    client.dispose();
  });
  return _Harness(
    store: storage,
    backend: api,
    client: client,
    service: service,
  );
}

Future<void> _expectSignInFailure(
  AuthService service,
  AuthFailureKind kind,
) async {
  await expectLater(
    service.signIn(SignInProvider.google),
    throwsA(
      isA<AuthFailure>()
          .having((failure) => failure.kind, 'kind', kind)
          .having((failure) => failure.message, 'message', isNotEmpty),
    ),
  );
}

Future<void> _waitUntil(bool Function() condition) async {
  for (var attempt = 0; attempt < 400; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('Condition was not met');
}

Future<void> _expectPortReleased(int port) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  await server.close(force: true);
}

OAuthBrowserLauncher _codeLauncher({
  String code = 'auth-code',
  void Function(Uri authorizationUri)? onAuthorization,
}) {
  return (authorizationUri) async {
    onAuthorization?.call(authorizationUri);
    final redirectTo = Uri.parse(
      authorizationUri.queryParameters['redirect_to']!,
    );
    final response = await http.get(
      redirectTo.replace(queryParameters: {'code': code}),
    );
    return response.statusCode == 200;
  };
}

OAuthBrowserLauncher _errorLauncher(String error) {
  return (authorizationUri) async {
    final redirectTo = Uri.parse(
      authorizationUri.queryParameters['redirect_to']!,
    );
    final response = await http.get(
      redirectTo.replace(
        queryParameters: {
          'error': error,
          'error_description': 'secret-description',
        },
      ),
    );
    return response.statusCode == 200;
  };
}

String _accessToken({required Duration expiresIn}) {
  String encode(Map<String, Object?> payload) {
    return base64Url
        .encode(utf8.encode(jsonEncode(payload)))
        .replaceAll('=', '');
  }

  final expiresAt =
      DateTime.now().millisecondsSinceEpoch ~/ 1000 + expiresIn.inSeconds;
  return 'header.${encode({'sub': 'user-1', 'exp': expiresAt})}.sig';
}

Map<String, Object?> _sessionJson({
  required String accessToken,
  String refreshToken = 'refresh-token-1',
}) {
  return {
    'access_token': accessToken,
    'expires_in': 3600,
    'refresh_token': refreshToken,
    'token_type': 'bearer',
    'user': {
      'id': 'user-1',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00Z',
    },
  };
}

class _Harness {
  _Harness({
    required this.store,
    required this.backend,
    required this.client,
    required this.service,
  });

  final _MemoryKeyValueStore store;
  final _TestBackend backend;
  final GoTrueClient client;
  final SupabaseAuthService service;
}

class _NotificationRecorder {
  _NotificationRecorder(this._service) {
    _service.addListener(_record);
  }

  final AuthService _service;
  final List<bool> values = [];

  void _record() {
    values.add(_service.isSignedIn);
  }

  void dispose() {
    _service.removeListener(_record);
  }
}

class _TestBackend {
  _TestBackend({
    Map<String, Object?>? tokenSession,
    Map<String, Object?>? refreshSession,
    this.tokenStatus = 200,
    this.refreshStatus = 200,
    this.refreshErrorBody,
    this.tokenError,
    this.logoutError,
  }) : tokenSession =
           tokenSession ??
           _sessionJson(
             accessToken: _accessToken(expiresIn: const Duration(hours: 1)),
           ),
       refreshSession =
           refreshSession ??
           _sessionJson(
             accessToken: _accessToken(expiresIn: const Duration(hours: 2)),
             refreshToken: 'refresh-token-2',
           );

  Map<String, Object?> tokenSession;
  Map<String, Object?> refreshSession;
  final int tokenStatus;
  final int refreshStatus;
  Map<String, Object?>? refreshErrorBody;
  Object? tokenError;
  Object? refreshError;
  Object? logoutError;

  final List<http.Request> requests = [];
  int tokenRequests = 0;
  int refreshRequests = 0;
  int logoutRequests = 0;

  late final MockClient client = MockClient((request) async {
    requests.add(request);
    final path = request.url.path;
    final grantType = request.url.queryParameters['grant_type'];
    if (path.endsWith('/token') && grantType == 'pkce') {
      tokenRequests++;
      final error = tokenError;
      if (error != null) throw error;
      if (tokenStatus != 200) {
        return http.Response(
          jsonEncode({'error_code': 'invalid_grant', 'msg': 'exchange failed'}),
          tokenStatus,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode(tokenSession),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/token') && grantType == 'refresh_token') {
      refreshRequests++;
      final error = refreshError;
      if (error != null) throw error;
      if (refreshStatus != 200) {
        return http.Response(
          jsonEncode(
            refreshErrorBody ??
                {'error_code': 'invalid_grant', 'msg': 'invalid refresh'},
          ),
          refreshStatus,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode(refreshSession),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path.endsWith('/logout')) {
      logoutRequests++;
      final error = logoutError;
      if (error != null) throw error;
      return http.Response('', 204);
    }
    return http.Response('unexpected request', 404);
  });
}

class _MemoryKeyValueStore implements KeyValueStore {
  _MemoryKeyValueStore([Map<String, String>? initialValues])
    : values = {...?initialValues};

  final Map<String, String> values;
  final List<String> writtenKeys = [];
  final List<String> deletedKeys = [];

  bool failReads = false;
  bool failWrites = false;
  Object? sessionWriteError;
  Completer<void>? sessionWriteStarted;
  Completer<void>? sessionWriteRelease;
  void Function(String key)? onWriteAttempt;

  int sessionWrites() {
    return writtenKeys.where((key) => key == 'auth.session').length;
  }

  @override
  Future<String?> read(String key) async {
    if (failReads) {
      throw StateError('read failed');
    }
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    onWriteAttempt?.call(key);
    if (key == 'auth.session') {
      final started = sessionWriteStarted;
      if (started != null && !started.isCompleted) {
        started.complete();
      }
      final release = sessionWriteRelease;
      if (release != null) {
        await release.future;
      }
    }
    if (failWrites) {
      throw StateError('write failed');
    }
    final error = key == 'auth.session' ? sessionWriteError : null;
    if (error != null) {
      throw error;
    }
    values[key] = value;
    writtenKeys.add(key);
  }

  @override
  Future<void> delete(String key) async {
    deletedKeys.add(key);
    values.remove(key);
  }
}
