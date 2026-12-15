import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('renders placeholder screen', (tester) async {
    final config = AppConfig(
      apiBaseUrl: 'https://api.example.test',
      supabaseUrl: 'https://project.supabase.co',
      supabasePublishableKey: 'sb_publishable_test',
    );

    await tester.pumpWidget(GachaApp(config: config));

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Gacha'), findsOneWidget);
  });
}
