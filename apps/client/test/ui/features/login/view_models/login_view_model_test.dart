import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/ui/features/login/view_models/login_view_model.dart';

void main() {
  test('starts idle without an error', () {
    final auth = _FakeAuthService();
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);

    expect(viewModel.isSigningIn, isFalse);
    expect(viewModel.signingInProvider, isNull);
    expect(viewModel.errorMessage, isNull);
  });

  test('tracks the active provider and clears loading on success', () async {
    final gate = Completer<void>();
    final auth = _FakeAuthService()..nextSignIn = gate.future;
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);
    var notifications = 0;
    viewModel.addListener(() => notifications++);

    final signIn = viewModel.signIn(SignInProvider.github);

    expect(auth.calls, [SignInProvider.github]);
    expect(viewModel.isSigningIn, isTrue);
    expect(viewModel.signingInProvider, SignInProvider.github);
    expect(viewModel.errorMessage, isNull);

    gate.complete();
    await signIn;

    expect(viewModel.isSigningIn, isFalse);
    expect(viewModel.signingInProvider, isNull);
    expect(viewModel.errorMessage, isNull);
    expect(notifications, 2);
  });

  test('ignores a second sign in while one is in progress', () async {
    final gate = Completer<void>();
    final auth = _FakeAuthService()..nextSignIn = gate.future;
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);

    final first = viewModel.signIn(SignInProvider.google);
    await viewModel.signIn(SignInProvider.github);

    expect(auth.calls, [SignInProvider.google]);

    gate.complete();
    await first;
  });

  test('shows an AuthFailure message and clears it on retry', () async {
    final auth = _FakeAuthService()
      ..nextSignIn = Future<void>.error(
        const AuthFailure(
          kind: AuthFailureKind.providerError,
          message: 'Sign in was not completed.',
        ),
      );
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);

    await viewModel.signIn(SignInProvider.google);

    expect(viewModel.isSigningIn, isFalse);
    expect(viewModel.errorMessage, 'Sign in was not completed.');

    final gate = Completer<void>();
    auth.nextSignIn = gate.future;
    final retry = viewModel.signIn(SignInProvider.github);

    expect(viewModel.isSigningIn, isTrue);
    expect(viewModel.signingInProvider, SignInProvider.github);
    expect(viewModel.errorMessage, isNull);

    gate.complete();
    await retry;
    expect(viewModel.errorMessage, isNull);
  });

  test('does not update state after dispose', () async {
    final gate = Completer<void>();
    final auth = _FakeAuthService()..nextSignIn = gate.future;
    final viewModel = LoginViewModel(auth);
    var notifications = 0;
    viewModel.addListener(() => notifications++);

    final signIn = viewModel.signIn(SignInProvider.google);
    expect(notifications, 1);
    viewModel.dispose();

    gate.complete();
    await signIn;

    expect(notifications, 1);
  });
}

class _FakeAuthService extends ChangeNotifier implements AuthService {
  final List<SignInProvider> calls = [];
  Future<void>? nextSignIn;
  final bool _signedIn = false;

  @override
  bool get isSignedIn => _signedIn;

  @override
  Future<void> signIn(SignInProvider signInProvider) async {
    calls.add(signInProvider);
    final future = nextSignIn;
    if (future != null) {
      await future;
    }
  }
}
