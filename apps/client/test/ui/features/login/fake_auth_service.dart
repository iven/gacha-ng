import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gacha/data/services/auth/auth_service.dart';

class FakeAuthService extends ChangeNotifier implements AuthService {
  FakeAuthService([this._signedIn = false]);

  final List<SignInProvider> calls = [];
  int signOutCalls = 0;
  int cancelCalls = 0;
  Future<void>? nextSignIn;
  Object? nextSignInError;
  bool _signedIn;
  Completer<void>? _activeSignInCancellation;

  @override
  bool get isSignedIn => _signedIn;

  void setSignedIn(bool value) {
    if (_signedIn == value) return;
    _signedIn = value;
    notifyListeners();
  }

  @override
  Future<void> signIn(SignInProvider signInProvider) async {
    calls.add(signInProvider);
    final error = nextSignInError;
    if (error != null) {
      throw error;
    }
    final future = nextSignIn;
    if (future == null) {
      return;
    }
    final cancellation = Completer<void>();
    _activeSignInCancellation = cancellation;
    try {
      await Future.any([future, cancellation.future]);
    } finally {
      _activeSignInCancellation = null;
    }
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    setSignedIn(false);
  }

  @override
  void cancelSignIn() {
    cancelCalls++;
    final cancellation = _activeSignInCancellation;
    if (cancellation != null && !cancellation.isCompleted) {
      cancellation.complete();
    }
  }
}
