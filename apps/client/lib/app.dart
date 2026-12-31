import 'package:gacha/config/app_config.dart';
import 'package:gacha/data/services/network/api_client.dart';
import 'package:gacha/data/services/storage/local_storage.dart';
import 'package:gacha/data/services/storage/preferences_key_value_store.dart';
import 'package:gacha/data/services/storage/secure_key_value_store.dart';
import 'package:gacha/routing/router.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:quaky/quaky.dart';

class GachaApp extends StatefulWidget {
  const GachaApp({super.key, required this.config, this.windowHost});

  final AppConfig config;
  final QuakyWindowHost? windowHost;

  @override
  State<GachaApp> createState() => _GachaAppState();
}

class _GachaAppState extends State<GachaApp> {
  late final GoRouter _router;

  @override
  void initState() {
    super.initState();
    _router = createAppRouter();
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
        Provider<ApiClient>(
          create: (context) =>
              ApiClient(baseUrl: context.read<AppConfig>().apiBaseUrl),
          dispose: (_, client) => client.close(),
        ),
        Provider<LocalStorage>(
          create: (_) => LocalStorage(
            secure: SecureKeyValueStore(),
            preferences: PreferencesKeyValueStore(),
          ),
        ),
      ],
      child: MaterialApp.router(routerConfig: _router),
    );
  }
}
