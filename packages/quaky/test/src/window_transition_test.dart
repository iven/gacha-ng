import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_transition.dart';

void main() {
  test('maxTransitionSize covers the expand curve peak', () {
    const collapsed = Size(360, 1);
    const expanded = Size(360, 480);

    var peakHeight = expanded.height;
    for (var i = 0; i <= 1000; i++) {
      final value = expandCurve.transform(i / 1000);
      final height =
          collapsed.height + (expanded.height - collapsed.height) * value;
      if (height > peakHeight) {
        peakHeight = height;
      }
    }

    final maximum = maxTransitionSize(expanded: expanded, collapsed: collapsed);
    expect(maximum.width, expanded.width);
    expect(maximum.height, greaterThanOrEqualTo(peakHeight));
    expect(peakHeight, greaterThan(expanded.height));
  });
}
