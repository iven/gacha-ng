import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_bounds.dart';

void main() {
  group('physicalBoundsToLogical', () {
    test('converts physical bounds using the display scale factor', () {
      final logical = physicalBoundsToLogical(
        physicalBounds: const Rect.fromLTWH(0, 0, 2560, 1440),
        scaleFactor: 1.5,
      );

      expect(logical.left, 0);
      expect(logical.top, 0);
      expect(logical.width, closeTo(1706.6667, 0.001));
      expect(logical.height, closeTo(960, 0.001));
    });

    test('centers on a scaled display', () {
      final logical = physicalBoundsToLogical(
        physicalBounds: const Rect.fromLTWH(0, 0, 2560, 1440),
        scaleFactor: 1.5,
      );
      final bounds = topCenterBounds(
        windowSize: const Size(360, 32),
        displayBounds: logical,
      );

      expect(bounds.left, closeTo(673.3333, 0.001));
      expect(bounds.top, 0);
      expect(bounds.width, closeTo(360, 0.001));
      expect(bounds.height, 32);
    });

    test('rejects non-finite or non-positive scale factors', () {
      for (final scaleFactor in [
        0.0,
        -1.0,
        -0.5,
        double.nan,
        double.infinity,
      ]) {
        expect(
          () => physicalBoundsToLogical(
            physicalBounds: const Rect.fromLTWH(0, 0, 1920, 1080),
            scaleFactor: scaleFactor,
          ),
          throwsArgumentError,
        );
      }
    });
  });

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
}
