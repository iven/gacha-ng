import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quaky/quaky.dart';

void main() {
  configureAppLogging();
  AppLogger('main').info('Starting Gacha');
  final windowHost = QuakyWindowHost.isSupported ? QuakyWindowHost() : null;
  windowHost?.collapse();
  final app = GachaApp(config: AppConfig.current, windowHost: windowHost);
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
