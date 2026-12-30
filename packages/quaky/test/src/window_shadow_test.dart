import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_shadow.dart';
import 'package:quaky/src/window_transition.dart';

void main() {
  test('matches DynamicNotchKit shadow values at each state', () {
    final collapsed = notchShadow(progress: 0, hoverAmount: 0);
    expect(collapsed.opacity, 0);
    expect(collapsed.blurRadius, 10);

    final collapsedHover = notchShadow(progress: 0, hoverAmount: 1);
    expect(collapsedHover.opacity, 0.8);
    expect(collapsedHover.blurRadius, 20);

    final expanded = notchShadow(progress: 1, hoverAmount: 0);
    expect(expanded.opacity, 0.5);
    expect(expanded.blurRadius, 10);

    final expandedHover = notchShadow(progress: 1, hoverAmount: 1);
    expect(expandedHover.opacity, 0.8);
    expect(expandedHover.blurRadius, 20);
  });

  test('clamps progress when the expand curve overshoots', () {
    var peak = 0.0;
    for (var i = 0; i <= 1000; i++) {
      final value = expandCurve.transform(i / 1000);
      if (value > peak) {
        peak = value;
      }
    }
    expect(peak, greaterThan(1));
    expect(notchShadow(progress: peak, hoverAmount: 0).opacity, 0.5);
  });

  test('interpolates opacity and blur radius with progress and hover', () {
    final half = notchShadow(progress: 0.5, hoverAmount: 0.5);
    expect(half.opacity, closeTo(0.525, 1e-9));
    expect(half.blurRadius, 15);

    final partialHover = notchShadow(progress: 1, hoverAmount: 0.25);
    expect(partialHover.opacity, closeTo(0.575, 1e-9));
    expect(partialHover.blurRadius, 12.5);
  });

  testWidgets('animates the shadow over 500ms when hover changes', (
    tester,
  ) async {
    final style = ValueNotifier<NotchShadowStyle>((opacity: 0, blurRadius: 10));
    final controller = WindowShadowController(progress: 1, style: style);
    addTearDown(controller.dispose);
    expect(style.value, (opacity: 0.5, blurRadius: 10));

    controller.setHovering(true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(style.value.opacity, inExclusiveRange(0.5, 0.8));
    expect(style.value.blurRadius, inExclusiveRange(10, 20));

    await tester.pump(const Duration(milliseconds: 250));
    expect(style.value, (opacity: 0.8, blurRadius: 20));

    controller.setHovering(false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(style.value.opacity, inExclusiveRange(0.5, 0.8));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump();
    expect(style.value, (opacity: 0.5, blurRadius: 10));
  });
}
