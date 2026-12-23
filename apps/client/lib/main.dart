import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/logging/app_logger.dart';
import 'package:gacha/logging/app_logging.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  configureAppLogging();
  AppLogger('main').info('Starting Gacha');
  runApp(GachaApp(config: AppConfig.current));
}
