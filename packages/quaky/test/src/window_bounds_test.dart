import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_bounds.dart';

void main() {
  test('panelSizeFor returns half the display size', () {
    expect(panelSizeFor(const Size(1920, 1080)), const Size(960, 540));
  });

  group('topCenterBounds', () {
    test('centers the panel at the top edge of a display at the origin', () {
      const display = Rect.fromLTWH(0, 0, 1920, 1080);
      final bounds = topCenterBounds(
        windowSize: panelSizeFor(display.size),
        displayBounds: display,
      );

      expect(bounds, const Rect.fromLTWH(480, 0, 960, 540));
    });

    test('handles nonzero and negative display origins', () {
      final nonzero = topCenterBounds(
        windowSize: const Size(960, 540),
        displayBounds: const Rect.fromLTWH(1920, 100, 2560, 1440),
      );
      final negative = topCenterBounds(
        windowSize: const Size(960, 540),
        displayBounds: const Rect.fromLTWH(-1920, -200, 1920, 1080),
      );

      expect(nonzero, const Rect.fromLTWH(2720, 100, 960, 540));
      expect(negative, const Rect.fromLTWH(-1440, -200, 960, 540));
    });
  });
}
