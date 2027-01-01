import 'package:gacha/config/app_config.dart';
import 'package:gacha/data/services/auth/auth_service.dart';
import 'package:gacha/data/services/network/api_client.dart';
import 'package:gacha/data/services/storage/local_storage.dart';
import 'package:gacha/routing/router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:quaky/quaky.dart';

class GachaApp extends StatefulWidget {
  const GachaApp({
    super.key,
    required this.config,
    required this.localStorage,
    required this.authService,
    this.windowHost,
  });

  final AppConfig config;
  final LocalStorage localStorage;
  final AuthService authService;
  final QuakyWindowHost? windowHost;

  @override
  State<GachaApp> createState() => _GachaAppState();
}

class _GachaAppState extends State<GachaApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter(widget.authService);
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<AppConfig>.value(value: widget.config),
        Provider<QuakyWindowHost?>.value(value: widget.windowHost),
        Provider<LocalStorage>.value(value: widget.localStorage),
        ListenableProvider<AuthService>.value(value: widget.authService),
        Provider<ApiClient>(
          create: (context) =>
              ApiClient(baseUrl: context.read<AppConfig>().apiBaseUrl),
          dispose: (_, client) => client.close(),
        ),
      ],
      child: MaterialApp.router(routerConfig: _router),
    );
  }
}
