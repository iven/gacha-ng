import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/ui/features/home/views/home_view.dart';
import 'package:gacha/ui/features/login/views/login_view.dart';
import 'package:go_router/go_router.dart';

GoRouter createAppRouter(AuthService authService) {
  return GoRouter(
    refreshListenable: authService,
    routes: [
      GoRoute(
        path: '/',
        redirect: (_, _) => authService.isSignedIn ? null : '/login',
        builder: (context, state) => const HomeView(),
      ),
      GoRoute(
        path: '/login',
        redirect: (_, _) => authService.isSignedIn ? '/' : null,
        builder: (context, state) => const LoginView(),
      ),
    ],
  );
}
