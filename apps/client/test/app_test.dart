import 'package:flutter_test/flutter_test.dart';
import 'package:gacha/app.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('renders placeholder screen', (tester) async {
    await tester.pumpWidget(const GachaApp());

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.text('Gacha'), findsOneWidget);
  });
}
