import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/data/services/auth/oauth_loopback_flow.dart';
import 'package:gacha/data/services/auth/supabase_auth_storage.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseAuthService extends ChangeNotifier implements AuthService {
  SupabaseAuthService._(this._client, this._sessionStorage, this._oauthFlow);

  static const _browserLaunchFailedMessage =
      'Could not open the browser. Please try again.';
  static const _providerErrorMessage =
      'Sign in was not completed. Please try again.';
  static const _sessionExchangeFailedMessage =
      'Could not finish signing in. Please try again.';
  static const _callbackTimeoutMessage = 'Sign in timed out. Please try again.';
  static const _secureStorageFailedMessage =
      'Could not save your sign-in securely. Check secure storage and try '
      'again.';

  final GoTrueClient _client;
  final SecureSessionStorage _sessionStorage;
  final OAuthLoopbackFlow _oauthFlow;
  final AppLogger _logger = AppLogger('SupabaseAuthService');

  StreamSubscription<AuthState>? _subscription;
  bool _isSignedIn = false;
  Completer<void>? _signInCancellation;

  static Future<SupabaseAuthService> restore({
    required GoTrueClient client,
    required SecureSessionStorage sessionStorage,
    required OAuthLoopbackFlow oauthFlow,
  }) async {
    final service = SupabaseAuthService._(client, sessionStorage, oauthFlow);
    service._subscribe();
    await service._restoreStoredSession();
    return service;
  }

  @override
  bool get isSignedIn => _isSignedIn;

  @override
  Future<void> signIn(SignInProvider signInProvider) async {
    final cancellation = Completer<void>();
    _signInCancellation = cancellation;
    try {
      final OAuthCallbackResult result;
      try {
        result = await _oauthFlow.run(
          buildAuthorizationUrl: (callbackUri) async {
            final response = await _client.getOAuthSignInUrl(
              provider: _oauthProviderFor(signInProvider),
              redirectTo: callbackUri.toString(),
            );
            return response.url;
          },
          cancelSignal: cancellation.future,
        );
      } on SecureStorageException catch (error) {
        _failSignIn(
          AuthFailureKind.secureStorageFailed,
          _secureStorageFailedMessage,
          detail: _describeError(error),
        );
      } on OAuthBrowserLaunchException catch (error) {
        _failSignIn(
          AuthFailureKind.browserLaunchFailed,
          _browserLaunchFailedMessage,
          detail: _describeError(error),
        );
      } catch (error) {
        _failSignIn(
          AuthFailureKind.providerError,
          _providerErrorMessage,
          detail: _describeError(error),
        );
      }

      switch (result) {
        case OAuthCallbackCancelled():
          return;
        case OAuthCallbackError(:final errorCode):
          _failSignIn(
            AuthFailureKind.providerError,
            _providerErrorMessage,
            detail: _describeOAuthErrorCode(errorCode),
          );
        case OAuthCallbackTimeout():
          _failSignIn(AuthFailureKind.callbackTimeout, _callbackTimeoutMessage);
        case OAuthCallbackCode(:final callbackUri):
          await _exchangeAndPersist(callbackUri);
      }
    } finally {
      _signInCancellation = null;
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.signOut();
    } catch (error) {
      _logger.warning('Sign out request failed: ${_describeError(error)}');
    }
    _setSignedIn(false);
    await _sessionStorage.removeSession();
  }

  @override
  void cancelSignIn() {
    final cancellation = _signInCancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.dispose();
  }

  void _subscribe() {
    _subscription = _client.onAuthStateChange.listen(
      _handleAuthStateChange,
      onError: (Object error, StackTrace stackTrace) {
        _logger.warning('Auth state change error: ${_describeError(error)}');
      },
    );
  }

  Future<void> _restoreStoredSession() async {
    final storedSession = await _sessionStorage.readSession();
    if (storedSession == null) {
      return;
    }
    try {
      await _client.setInitialSession(storedSession);
    } catch (error) {
      _logger.warning(
        'Failed to restore stored session: ${_describeError(error)}',
      );
      await _sessionStorage.removeSession();
      return;
    }

    final session = _client.currentSession;
    _isSignedIn = session != null;
    if (session != null && session.isExpired) {
      _recoverExpiredSession(storedSession);
    }
  }

  void _recoverExpiredSession(String storedSession) {
    unawaited(
      _client
          .recoverSession(storedSession)
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stackTrace) {
              _logger.warning(
                'Background session recovery failed: ${_describeError(error)}',
              );
            },
          ),
    );
  }

  void _handleAuthStateChange(AuthState state) {
    if (state.event == AuthChangeEvent.initialSession) {
      return;
    }
    if (state.event == AuthChangeEvent.signedOut) {
      _setSignedIn(false);
      unawaited(_sessionStorage.removeSession());
      return;
    }
    if (_signInCancellation != null) {
      return;
    }
    _setSignedIn(_client.currentSession != null);
    final session = state.session;
    if (session != null) {
      unawaited(_persistSessionInBackground(session));
    }
  }

  Future<void> _exchangeAndPersist(Uri callbackUri) async {
    final AuthSessionUrlResponse response;
    try {
      response = await _client.getSessionFromUrl(callbackUri);
    } catch (error) {
      _failSignIn(
        AuthFailureKind.sessionExchangeFailed,
        _sessionExchangeFailedMessage,
        detail: _describeError(error),
      );
    }

    final session = response.session;
    try {
      await _sessionStorage.persistSession(jsonEncode(session.toJson()));
    } catch (error) {
      _discardSessionAfterFailedSignIn();
      _failSignIn(
        AuthFailureKind.secureStorageFailed,
        _secureStorageFailedMessage,
        detail: _describeError(error),
      );
    }

    _isSignedIn = true;
    notifyListeners();
  }

  Future<void> _persistSessionInBackground(Session session) async {
    try {
      await _sessionStorage.persistSession(jsonEncode(session.toJson()));
    } catch (error) {
      _logger.warning(
        'Failed to persist session update in background: '
        '${_describeError(error)}',
      );
    }
  }

  void _discardSessionAfterFailedSignIn() {
    unawaited(
      _client.signOut().then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {
          _logger.warning(
            'Sign out request after failed sign in did not complete: '
            '${_describeError(error)}',
          );
        },
      ),
    );
  }

  void _setSignedIn(bool value) {
    if (_isSignedIn == value) {
      return;
    }
    _isSignedIn = value;
    notifyListeners();
  }

  Never _failSignIn(AuthFailureKind kind, String message, {String? detail}) {
    final suffix = detail == null ? '' : ' ($detail)';
    _logger.warning('Sign in failed: ${kind.name}$suffix');
    throw AuthFailure(kind: kind, message: message);
  }

  static OAuthProvider _oauthProviderFor(SignInProvider provider) {
    return switch (provider) {
      SignInProvider.google => OAuthProvider.google,
      SignInProvider.github => OAuthProvider.github,
    };
  }

  static String _describeError(Object error) {
    final type = error.runtimeType.toString();
    if (error is AuthException && error.statusCode != null) {
      return '$type (HTTP ${error.statusCode})';
    }
    return type;
  }

  static String _describeOAuthErrorCode(String? code) {
    if (code == null || code.isEmpty) {
      return 'oauth error unknown';
    }
    if (!RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(code)) {
      return 'oauth error invalid';
    }
    return 'oauth error $code';
  }
}
