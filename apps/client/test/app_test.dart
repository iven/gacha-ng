import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/app.dart';
import 'package:gacha/config/app_config.dart';
import 'package:gacha/data/services/network/api_client.dart';
import 'package:gacha/data/services/storage/local_storage.dart';
import 'package:gacha/ui/features/home/views/home_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:quaky/quaky.dart';

void main() {
  final config = AppConfig(
    apiBaseUrl: 'https://api.example.test',
    supabaseUrl: 'https://project.supabase.co',
    supabasePublishableKey: 'sb_publishable_test',
  );

  testWidgets('renders home view through router and provides dependencies', (
    tester,
  ) async {
    await tester.pumpWidget(GachaApp(config: config));
    await tester.pumpAndSettle();

    expect(find.byType(HomeView), findsOneWidget);
    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Gacha'), findsOneWidget);
    expect(find.text('Pin'), findsNothing);
    expect(find.text('Keep collapsed 5s'), findsNothing);
    expect(find.text('Expand without focus 3s'), findsNothing);
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Auto collapse: 1s'), findsNothing);
    expect(find.byKey(const Key('auto-collapse-progress')), findsNothing);

    final context = tester.element(find.byType(HomeView));
    expect(context.read<AppConfig>(), same(config));
    expect(context.read<ApiClient>(), isA<ApiClient>());
    expect(context.read<LocalStorage>(), isA<LocalStorage>());
    expect(context.read<QuakyWindowHost?>(), isNull);
  });

  testWidgets('shows pin button when a window host is provided', (
    tester,
  ) async {
    final windowHost = QuakyWindowHost();

    await tester.pumpWidget(GachaApp(config: config, windowHost: windowHost));
    await tester.pumpAndSettle();

    expect(find.text('Pin'), findsOneWidget);
    expect(find.text('Keep collapsed 5s'), findsOneWidget);
    expect(find.text('Expand without focus 3s'), findsOneWidget);
    expect(find.text('Auto collapse: 1s'), findsOneWidget);
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byKey(const Key('auto-collapse-progress')), findsOneWidget);

    final context = tester.element(find.byType(HomeView));
    expect(context.read<QuakyWindowHost?>(), same(windowHost));
  });

  testWidgets('updates the auto-collapse delay from the slider', (
    tester,
  ) async {
    final windowHost = QuakyWindowHost();

    await tester.pumpWidget(GachaApp(config: config, windowHost: windowHost));
    await tester.pumpAndSettle();

    final slider = tester.widget<Slider>(find.byType(Slider));
    slider.onChanged!(3);
    await tester.pump();

    expect(find.text('Auto collapse: 3s'), findsOneWidget);
    expect(windowHost.autoCollapseDelay, const Duration(seconds: 3));
  });

  testWidgets('initializes the slider from the host auto-collapse delay', (
    tester,
  ) async {
    final windowHost = QuakyWindowHost()
      ..setAutoCollapseDelay(const Duration(seconds: 4));

    await tester.pumpWidget(GachaApp(config: config, windowHost: windowHost));
    await tester.pumpAndSettle();

    expect(find.text('Auto collapse: 4s'), findsOneWidget);
    expect(tester.widget<Slider>(find.byType(Slider)).value, 4);
  });
}
