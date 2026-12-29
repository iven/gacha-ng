import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_bounds.dart';
import 'package:quaky/src/window_transition.dart';

void main() {
  test('maxTransitionBounds covers the expand curve peak', () {
    final geometry = resolveWindowGeometry(
      displayBounds: const Rect.fromLTWH(0, 0, 1920, 1080),
    );

    var peakHeight = geometry.expanded.height;
    for (var i = 0; i <= 1000; i++) {
      final value = expandCurve.transform(i / 1000);
      final height =
          geometry.collapsed.height +
          (geometry.expanded.height - geometry.collapsed.height) * value;
      if (height > peakHeight) {
        peakHeight = height;
      }
    }

    final maximum = maxTransitionBounds(geometry);
    expect(maximum.width, geometry.expanded.width);
    expect(maximum.height, greaterThanOrEqualTo(peakHeight));
    expect(peakHeight, greaterThan(geometry.expanded.height));
  });
}
