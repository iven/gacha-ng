import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_bounds.dart';
import 'package:quaky/src/window_transition.dart';

void main() {
  test('maxTransitionSize covers the expand curve peak', () {
    var peakHeight = expandedWindowSize.height;
    for (var i = 0; i <= 1000; i++) {
      final value = expandCurve.transform(i / 1000);
      final height =
          collapsedWindowSize.height +
          (expandedWindowSize.height - collapsedWindowSize.height) * value;
      if (height > peakHeight) {
        peakHeight = height;
      }
    }

    final maximum = maxTransitionSize(
      expanded: expandedWindowSize,
      collapsed: collapsedWindowSize,
    );
    expect(maximum.width, expandedWindowSize.width);
    expect(maximum.height, greaterThanOrEqualTo(peakHeight));
    expect(peakHeight, greaterThan(expandedWindowSize.height));
  });
}
