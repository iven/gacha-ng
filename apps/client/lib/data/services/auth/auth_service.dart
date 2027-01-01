import 'package:flutter/foundation.dart';

enum SignInProvider { google, github }

enum AuthFailureKind {
  browserLaunchFailed,
  providerError,
  sessionExchangeFailed,
  callbackTimeout,
  secureStorageFailed,
}

class AuthFailure implements Exception {
  const AuthFailure({required this.kind, required this.message});

  final AuthFailureKind kind;
  final String message;

  @override
  String toString() => 'AuthFailure(${kind.name})';
}

abstract interface class AuthService implements Listenable {
  bool get isSignedIn;

  Future<void> signIn(SignInProvider signInProvider);

  Future<void> signOut();

  void cancelSignIn();
}
