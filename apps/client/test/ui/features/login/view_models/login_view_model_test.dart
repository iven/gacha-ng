import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/ui/features/login/view_models/login_view_model.dart';

import '../fake_auth_service.dart';

void main() {
  test('starts idle without an error', () {
    final auth = FakeAuthService();
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);

    expect(viewModel.signingInProvider, isNull);
    expect(viewModel.errorMessage, isNull);
    viewModel.cancelSignIn();
    expect(auth.cancelCalls, 0);
  });

  test('tracks the active provider and clears loading on success', () async {
    final gate = Completer<void>();
    final auth = FakeAuthService()..nextSignIn = gate.future;
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);
    var notifications = 0;
    viewModel.addListener(() => notifications++);

    final signIn = viewModel.signIn(SignInProvider.github);

    expect(auth.calls, [SignInProvider.github]);
    expect(viewModel.signingInProvider, SignInProvider.github);
    expect(viewModel.errorMessage, isNull);

    gate.complete();
    await signIn;

    expect(viewModel.signingInProvider, isNull);
    expect(viewModel.errorMessage, isNull);
    expect(notifications, 2);
  });

  test('shows an AuthFailure message and clears it on retry', () async {
    final auth = FakeAuthService()
      ..nextSignInError = const AuthFailure(
        kind: AuthFailureKind.providerError,
        message: 'Sign in was not completed.',
      );
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);

    await viewModel.signIn(SignInProvider.google);

    expect(viewModel.signingInProvider, isNull);
    expect(viewModel.errorMessage, 'Sign in was not completed.');

    auth.nextSignInError = null;
    final gate = Completer<void>();
    auth.nextSignIn = gate.future;
    final retry = viewModel.signIn(SignInProvider.github);

    expect(viewModel.signingInProvider, SignInProvider.github);
    expect(viewModel.errorMessage, isNull);

    gate.complete();
    await retry;
    expect(viewModel.errorMessage, isNull);
  });

  test('cancels a pending sign in and clears loading without error', () async {
    final gate = Completer<void>();
    final auth = FakeAuthService()..nextSignIn = gate.future;
    final viewModel = LoginViewModel(auth);
    addTearDown(viewModel.dispose);

    final signIn = viewModel.signIn(SignInProvider.google);
    expect(viewModel.signingInProvider, SignInProvider.google);

    viewModel.cancelSignIn();
    expect(auth.cancelCalls, 1);

    await signIn;
    expect(viewModel.signingInProvider, isNull);
    expect(viewModel.errorMessage, isNull);
    gate.complete();
  });

  test('does not update state after dispose', () async {
    final gate = Completer<void>();
    final auth = FakeAuthService()..nextSignIn = gate.future;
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
