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

    test('rejects non-finite or non-positive display dimensions', () {
      final invalidBounds = [
        const Rect.fromLTWH(0, 0, 0, 1080),
        const Rect.fromLTWH(0, 0, 1920, 0),
        const Rect.fromLTWH(0, 0, -1, 1080),
        const Rect.fromLTWH(0, 0, 1920, -1),
        const Rect.fromLTWH(0, 0, double.nan, 1080),
        const Rect.fromLTWH(0, 0, 1920, double.infinity),
        const Rect.fromLTWH(0, 0, double.infinity, 1080),
        const Rect.fromLTWH(0, 0, 1920, double.nan),
      ];

      for (final displayBounds in invalidBounds) {
        expect(
          () => topCenterBounds(
            windowSize: const Size(360, 32),
            displayBounds: displayBounds,
          ),
          throwsArgumentError,
        );
      }
    });
  });

  group('resolveWindowGeometry', () {
    test('uses the default collapsed size without a notch', () {
      final geometry = resolveWindowGeometry(
        displayBounds: const Rect.fromLTWH(0, 0, 1920, 1080),
      );

      expect(geometry.expanded, const Rect.fromLTWH(780, 0, 360, 480));
      expect(geometry.collapsed, const Rect.fromLTWH(780, 0, 360, 1));
    });

    test(
      'uses the notch size for the collapsed window with nonzero origin',
      () {
        final geometry = resolveWindowGeometry(
          displayBounds: const Rect.fromLTWH(1920, 100, 2560, 1440),
          notchSize: const Size(200, 32),
        );

        expect(geometry.expanded, const Rect.fromLTWH(3020, 100, 360, 480));
        expect(geometry.collapsed, const Rect.fromLTWH(3100, 100, 200, 32));
      },
    );

    test('handles negative display origins', () {
      final geometry = resolveWindowGeometry(
        displayBounds: const Rect.fromLTWH(-1920, -200, 1920, 1080),
        notchSize: const Size(200, 32),
      );

      expect(geometry.expanded, const Rect.fromLTWH(-1140, -200, 360, 480));
      expect(geometry.collapsed, const Rect.fromLTWH(-1060, -200, 200, 32));
    });

    test('rejects invalid display bounds', () {
      expect(
        () => resolveWindowGeometry(
          displayBounds: const Rect.fromLTWH(0, 0, 0, 1080),
        ),
        throwsArgumentError,
      );
    });

    test('rejects non-finite or non-positive notch dimensions', () {
      final invalidSizes = [
        Size.zero,
        const Size(-1, 32),
        const Size(200, -1),
        const Size(double.nan, 32),
        const Size(200, double.nan),
        const Size(double.infinity, 32),
        const Size(200, double.infinity),
      ];

      for (final notchSize in invalidSizes) {
        expect(
          () => resolveWindowGeometry(
            displayBounds: const Rect.fromLTWH(0, 0, 1920, 1080),
            notchSize: notchSize,
          ),
          throwsArgumentError,
        );
      }
    });
  });
}
