import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/data/services/auth/oauth_loopback_flow.dart';
import 'package:gacha/data/services/auth/supabase_auth_service.dart';
import 'package:gacha/data/services/auth/supabase_auth_storage.dart';
import 'package:gacha/data/services/network/timeout_http_client.dart';
import 'package:gacha/data/services/storage/local_storage.dart';
import 'package:gacha/data/services/storage/preferences_key_value_store.dart';
import 'package:gacha/data/services/storage/secure_key_value_store.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:quaky/quaky.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide LocalStorage;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  configureAppLogging();
  AppLogger('main').info('Starting Gacha');
  final config = AppConfig.current;
  final localStorage = LocalStorage(
    secure: const SecureKeyValueStore(),
    preferences: const PreferencesKeyValueStore(),
  );
  final timeoutHttpClient = TimeoutHttpClient(http.Client());
  final secureSessionStorage = SecureSessionStorage(localStorage.secure);
  final securePkceStorage = SecurePkceAsyncStorage(localStorage.secure);
  await Supabase.initialize(
    url: config.supabaseUrl,
    publishableKey: config.supabasePublishableKey,
    httpClient: timeoutHttpClient,
    debug: false,
    authOptions: FlutterAuthClientOptions(
      detectSessionInUri: false,
      localStorage: const EmptyLocalStorage(),
      pkceAsyncStorage: securePkceStorage,
    ),
  );
  final authService = await SupabaseAuthService.restore(
    client: Supabase.instance.client.auth,
    sessionStorage: secureSessionStorage,
    oauthFlow: OAuthLoopbackFlow(),
  );
  final windowHost = QuakyWindowHost.isSupported ? QuakyWindowHost() : null;
  windowHost?.collapse();
  final app = GachaApp(
    config: config,
    windowHost: windowHost,
    localStorage: localStorage,
    authService: authService,
  );
  runApp(
    windowHost == null
        ? app
        : QuakySurface(
            animation: windowHost.animation,
            shadowStyle: windowHost.shadowStyle,
            geometry: windowHost.geometry,
            backgroundColor: ThemeData().scaffoldBackgroundColor,
            child: SizedBox(width: 480, height: 360, child: app),
          ),
  );
}
