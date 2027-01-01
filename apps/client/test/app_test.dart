import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/data/services/network/api_client.dart';
import 'package:gacha/data/services/storage/key_value_store.dart';
import 'package:gacha/data/services/storage/local_storage.dart';
import 'package:gacha/ui/features/home/views/home_view.dart';
import 'package:gacha/ui/features/login/views/login_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:quaky/quaky.dart';

void main() {
  final config = AppConfig(
    apiBaseUrl: 'https://api.example.test',
    supabaseUrl: 'https://project.supabase.co',
    supabasePublishableKey: 'sb_publishable_test',
  );

  LocalStorage createLocalStorage() {
    return LocalStorage(
      secure: _MemoryKeyValueStore(),
      preferences: _MemoryKeyValueStore(),
    );
  }

  GachaApp createApp({
    required AuthService authService,
    QuakyWindowHost? windowHost,
    LocalStorage? localStorage,
  }) {
    return GachaApp(
      config: config,
      windowHost: windowHost,
      localStorage: localStorage ?? createLocalStorage(),
      authService: authService,
    );
  }

  testWidgets('renders home view through router and provides dependencies', (
    tester,
  ) async {
    final authService = _FakeAuthService(true);
    addTearDown(authService.dispose);
    final localStorage = createLocalStorage();

    await tester.pumpWidget(
      createApp(authService: authService, localStorage: localStorage),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomeView), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Gacha'), findsOneWidget);
    expect(find.text('Pin'), findsNothing);
    expect(find.text('Keep collapsed 5s'), findsNothing);
    expect(find.text('Expand without focus 3s'), findsNothing);
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Auto collapse: 1s'), findsNothing);
    expect(find.byKey(const Key('auto-collapse-progress')), findsNothing);

    final context = tester.element(find.byType(HomeView));
    expect(context.read<AppConfig>(), same(config));
    expect(context.read<ApiClient>(), isA<ApiClient>());
    expect(context.read<LocalStorage>(), same(localStorage));
    expect(context.read<AuthService>(), same(authService));
    expect(context.read<QuakyWindowHost?>(), isNull);
  });

  testWidgets('shows pin button when a window host is provided', (
    tester,
  ) async {
    final authService = _FakeAuthService(true);
    addTearDown(authService.dispose);
    final windowHost = QuakyWindowHost();

    await tester.pumpWidget(
      createApp(authService: authService, windowHost: windowHost),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Keep collapsed 5s'), findsOneWidget);
    expect(find.text('Expand without focus 3s'), findsOneWidget);
    expect(find.text('Auto collapse: 1s'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byKey(const Key('auto-collapse-progress')), findsOneWidget);

    final context = tester.element(find.byType(HomeView));
    expect(context.read<QuakyWindowHost?>(), same(windowHost));
  });

  testWidgets('updates the auto-collapse delay from the slider', (
    tester,
  ) async {
    final authService = _FakeAuthService(true);
    addTearDown(authService.dispose);
    final windowHost = QuakyWindowHost();

    await tester.pumpWidget(
      createApp(authService: authService, windowHost: windowHost),
    );
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(3);
    await tester.pump();

    expect(find.text('Auto collapse: 3s'), findsOneWidget);
    expect(windowHost.autoCollapseDelay, const Duration(seconds: 3));
  });

  testWidgets('initializes the slider from the host auto-collapse delay', (
    tester,
  ) async {
    final authService = _FakeAuthService(true);
    addTearDown(authService.dispose);
    final windowHost = QuakyWindowHost()
      ..setAutoCollapseDelay(const Duration(seconds: 4));

    await tester.pumpWidget(
      createApp(authService: authService, windowHost: windowHost),
    );
    await tester.pumpAndSettle();

    expect(find.text('Auto collapse: 4s'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 4);
  });

  testWidgets('shows login page when signed out at startup', (tester) async {
    final authService = _FakeAuthService();
    addTearDown(authService.dispose);

    await tester.pumpWidget(createApp(authService: authService));
    await tester.pumpAndSettle();

    expect(find.byType(LoginView), findsOneWidget);
    expect(find.byType(HomeView), findsNothing);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with GitHub'), findsOneWidget);
  });

  testWidgets('navigates between login and home when auth state changes', (
    tester,
  ) async {
    final authService = _FakeAuthService();
    addTearDown(authService.dispose);

    await tester.pumpWidget(createApp(authService: authService));
    await tester.pumpAndSettle();
    expect(find.byType(LoginView), findsOneWidget);

    authService.setSignedIn(true);
    await tester.pumpAndSettle();
    expect(find.byType(HomeView), findsOneWidget);
    expect(find.byType(LoginView), findsNothing);

    authService.setSignedIn(false);
    await tester.pumpAndSettle();
    expect(find.byType(LoginView), findsOneWidget);
    expect(find.byType(HomeView), findsNothing);
  });

  testWidgets('stays on login when sign-in fails', (tester) async {
    final authService = _FakeAuthService()
      ..nextSignInError = const AuthFailure(
        kind: AuthFailureKind.sessionExchangeFailed,
        message: 'Could not finish signing in. Please try again.',
      );
    addTearDown(authService.dispose);

    await tester.pumpWidget(createApp(authService: authService));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue with Google'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(LoginView), findsOneWidget);
    expect(find.byType(HomeView), findsNothing);
    expect(
      find.text('Could not finish signing in. Please try again.'),
      findsOneWidget,
    );
    expect(authService.isSignedIn, isFalse);
  });
}

class _FakeAuthService extends ChangeNotifier implements AuthService {
  _FakeAuthService([this._signedIn = false]);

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

class _MemoryKeyValueStore implements KeyValueStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    _values.remove(key);
  }
}
