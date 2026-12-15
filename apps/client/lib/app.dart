import 'package:gacha/config/app_config.dart';
import 'package:material_ui/material_ui.dart';

class GachaApp extends StatelessWidget {
  const GachaApp({super.key, required this.config});

  final AppConfig config;

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(body: Center(child: Text('Gacha'))),
    );
  }
}
