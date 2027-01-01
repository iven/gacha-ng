import 'package:flutter/foundation.dart';
import 'package:gacha/data/services/auth/auth_service.dart';

class LoginViewModel extends ChangeNotifier {
  LoginViewModel(this._authService);

  final AuthService _authService;
  SignInProvider? _signingInProvider;
  String? _errorMessage;
  bool _disposed = false;

  SignInProvider? get signingInProvider => _signingInProvider;

  String? get errorMessage => _errorMessage;

  Future<void> signIn(SignInProvider provider) async {
    if (_disposed) {
      return;
    }
    _signingInProvider = provider;
    _errorMessage = null;
    notifyListeners();

    try {
      await _authService.signIn(provider);
    } on AuthFailure catch (failure) {
      if (!_disposed) {
        _errorMessage = failure.message;
      }
    } finally {
      if (!_disposed) {
        _signingInProvider = null;
        notifyListeners();
      }
    }
  }

  void cancelSignIn() {
    if (_disposed || _signingInProvider == null) {
      return;
    }
    _authService.cancelSignIn();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
