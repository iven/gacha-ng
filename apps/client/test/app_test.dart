import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/data/services/network/api_client.dart';
import 'package:gacha/data/services/storage/local_storage.dart';
import 'package:gacha/ui/features/home/views/home_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('renders home view through router and provides dependencies', (
    tester,
  ) async {
    final config = AppConfig(
      apiBaseUrl: 'https://api.example.test',
      supabaseUrl: 'https://project.supabase.co',
      supabasePublishableKey: 'sb_publishable_test',
    );

    await tester.pumpWidget(GachaApp(config: config));
    await tester.pumpAndSettle();

    expect(find.byType(HomeView), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Gacha'), findsOneWidget);

    final context = tester.element(find.byType(HomeView));
    expect(context.read<AppConfig>(), same(config));
    expect(context.read<ApiClient>(), isA<ApiClient>());
    expect(context.read<LocalStorage>(), isA<LocalStorage>());
  });
}
