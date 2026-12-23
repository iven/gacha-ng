import 'package:gacha/ui/features/home/views/home_view.dart';
import 'package:go_router/go_router.dart';

GoRouter createAppRouter() {
  return GoRouter(
    routes: [GoRoute(path: '/', builder: (context, state) => const HomeView())],
  );
}
