import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/ui/features/login/views/login_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../fake_auth_service.dart';

void main() {
  testWidgets('shows both sign-in buttons when signed out', (tester) async {
    await tester.pumpWidget(_wrap(FakeAuthService()));

    expect(find.text('Sign in to Gacha'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with GitHub'), findsOneWidget);
    expect(find.byType(FilledButton), findsNWidgets(2));
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('calls signIn with the matching provider', (tester) async {
    final auth = FakeAuthService();
    await tester.pumpWidget(_wrap(auth));

    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();
    expect(auth.calls, [SignInProvider.google]);

    await tester.tap(find.text('Continue with GitHub'));
    await tester.pumpAndSettle();
    expect(auth.calls, [SignInProvider.google, SignInProvider.github]);
  });

  testWidgets('disables both buttons and shows progress while signing in', (
    tester,
  ) async {
    final gate = Completer<void>();
    final auth = FakeAuthService()..nextSignIn = gate.future;
    await tester.pumpWidget(_wrap(auth));

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();

    final googleButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue with Google'),
    );
    final githubButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Continue with GitHub'),
    );
    expect(googleButton.onPressed, isNull);
    expect(githubButton.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Continue with Google'),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Continue with GitHub'),
          )
          .onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'shows Cancel while signing in and cancelling restores both buttons',
    (tester) async {
      tester.view.physicalSize = const Size(480, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gate = Completer<void>();
      final auth = FakeAuthService()..nextSignIn = gate.future;
      await tester.pumpWidget(_wrap(auth));

      expect(find.text('Cancel'), findsNothing);
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(find.text('Cancel'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(auth.cancelCalls, 1);
      await tester.pumpAndSettle();

      expect(find.text('Cancel'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Continue with Google'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Continue with GitHub'),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
      expect(auth.calls, [SignInProvider.google]);
      gate.complete();
    },
  );

  testWidgets('shows an AuthFailure message and allows retry', (tester) async {
    final auth = FakeAuthService()
      ..nextSignInError = const AuthFailure(
        kind: AuthFailureKind.callbackTimeout,
        message: 'Sign in timed out. Please try again.',
      );
    await tester.pumpWidget(_wrap(auth));

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Sign in timed out. Please try again.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    auth.nextSignInError = null;
    final gate = Completer<void>();
    auth.nextSignIn = gate.future;
    await tester.tap(find.text('Continue with GitHub'));
    await tester.pump();

    expect(find.text('Sign in timed out. Please try again.'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.complete();
    await tester.pumpAndSettle();
    expect(auth.calls, [SignInProvider.google, SignInProvider.github]);
  });

  testWidgets('fits the 480x360 Quaky window with an error message', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(480, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = FakeAuthService()
      ..nextSignInError = const AuthFailure(
        kind: AuthFailureKind.secureStorageFailed,
        message: 'Could not save your sign-in securely. Check secure storage and try again.',
      );
    await tester.pumpWidget(_wrap(auth));

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    await tester.pump();

    expect(
      find.textContaining('Could not save your sign-in securely'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

Widget _wrap(AuthService authService) {
  return MaterialApp(
    home: ListenableProvider<AuthService>.value(
      value: authService,
      child: const LoginView(),
    ),
  );
}
