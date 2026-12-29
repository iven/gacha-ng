import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_bounds.dart';

void main() {
  group('topCenterBounds', () {
    test('centers a window at the top edge of a display at the origin', () {
      final bounds = topCenterBounds(
        windowSize: const Size(360, 32),
        displayBounds: const Rect.fromLTWH(0, 0, 1920, 1080),
      );

      expect(bounds, const Rect.fromLTWH(780, 0, 360, 32));
    });

    test('handles nonzero and negative display origins', () {
      final nonzero = topCenterBounds(
        windowSize: const Size(360, 32),
        displayBounds: const Rect.fromLTWH(1920, 100, 2560, 1440),
      );
      final negative = topCenterBounds(
        windowSize: const Size(360, 32),
        displayBounds: const Rect.fromLTWH(-1920, -200, 1920, 1080),
      );

      expect(nonzero, const Rect.fromLTWH(3020, 100, 360, 32));
      expect(negative, const Rect.fromLTWH(-1140, -200, 360, 32));
    });
  });

  group('resolveWindowGeometry', () {
    test('uses the default collapsed size', () {
      final geometry = resolveWindowGeometry(
        displayBounds: const Rect.fromLTWH(0, 0, 1920, 1080),
      );

      expect(geometry.expanded, const Rect.fromLTWH(780, 0, 360, 480));
      expect(geometry.collapsed, const Rect.fromLTWH(780, 0, 360, 1));
    });

    test('handles negative display origins', () {
      final geometry = resolveWindowGeometry(
        displayBounds: const Rect.fromLTWH(-1920, -200, 1920, 1080),
      );

      expect(geometry.expanded, const Rect.fromLTWH(-1140, -200, 360, 480));
      expect(geometry.collapsed, const Rect.fromLTWH(-1140, -200, 360, 1));
    });
  });
}
