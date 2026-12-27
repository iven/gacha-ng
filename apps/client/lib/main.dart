import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:quaky/quaky.dart';

// Top bar window dimensions, in logical pixels.
const _initialWindowSize = Size(360, 32);

void main() {
  configureAppLogging();
  AppLogger('main').info('Starting Gacha');
  if (QuakyWindowHost.isSupported) {
    QuakyWindowHost(size: _initialWindowSize).show();
  }
  runApp(GachaApp(config: AppConfig.current));
}
