import 'package:flutter/foundation.dart';
import 'package:gacha/data/services/auth/auth_service.dart';

class FakeAuthService extends ChangeNotifier implements AuthService {
  FakeAuthService([this._signedIn = false]);

  final List<SignInProvider> calls = [];
  Future<void>? nextSignIn;
  Object? nextSignInError;
  bool _signedIn;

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
    if (future != null) {
      await future;
    }
  }
}
