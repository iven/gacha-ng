import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/notch_shape.dart';

void main() {
  test('clips the top shoulders and bottom corners', () {
    final path = notchPath(const Size(360, 480));

    expect(path.contains(const Offset(1, 1)), isFalse);
    expect(path.contains(const Offset(20, 20)), isTrue);
    expect(path.contains(const Offset(359, 1)), isFalse);
    expect(path.contains(const Offset(340, 20)), isTrue);

    expect(path.contains(const Offset(16, 479)), isFalse);
    expect(path.contains(const Offset(30, 479)), isTrue);
    expect(path.contains(const Offset(344, 479)), isFalse);
    expect(path.contains(const Offset(330, 479)), isTrue);
  });

  test('bottom corners follow the window height', () {
    final path = notchPath(const Size(360, 240));

    expect(path.contains(const Offset(16, 239)), isFalse);
    expect(path.contains(const Offset(30, 239)), isTrue);
    expect(path.contains(const Offset(20, 200)), isTrue);
  });

  test('path width follows the given size', () {
    final path = notchPath(const Size(200, 100));

    expect(path.contains(const Offset(190, 20)), isFalse);
    expect(path.contains(const Offset(180, 20)), isTrue);
    expect(path.contains(const Offset(100, 50)), isTrue);
  });

  test('scales corner radii down when height is below their sum', () {
    final path = notchPath(const Size(360, 17));

    expect(path.contains(const Offset(3, 1)), isFalse);
    expect(path.contains(const Offset(6, 1)), isTrue);
    expect(path.contains(const Offset(357, 1)), isFalse);
    expect(path.contains(const Offset(354, 1)), isTrue);
    expect(path.contains(const Offset(180, 8)), isTrue);
    expect(path.contains(const Offset(180, 17.1)), isFalse);
  });

  test('collapsed height uses the same shape without special cases', () {
    expect(() => notchPath(const Size(360, 1)), returnsNormally);
  });

  test(
    'notchHeightForProgress interpolates between collapsed and expanded',
    () {
      expect(notchHeightForProgress(0), 1);
      expect(notchHeightForProgress(0.5), 240.5);
      expect(notchHeightForProgress(1), 480);
    },
  );

  test('notchOutline samples the notch contour into a closed polygon', () {
    const size = Size(360, 480);
    final points = notchOutline(size);

    expect(points, hasLength(36));
    expect(points.first, Offset.zero);
    expect(points.last, const Offset(360, 0));
    expect(points, contains(const Offset(15, 15)));
    expect(points, contains(const Offset(15, 460)));
    expect(points, contains(const Offset(35, 480)));
    expect(points, contains(const Offset(325, 480)));
    expect(points, contains(const Offset(345, 460)));
    expect(points, contains(const Offset(345, 15)));
    for (final point in points) {
      expect(point.dx, inInclusiveRange(0, size.width));
      expect(point.dy, inInclusiveRange(0, size.height));
    }
  });

  test('notchOutline builds a valid polygon at collapsed height', () {
    final points = notchOutline(const Size(360, 1));

    expect(points, hasLength(36));
    for (final point in points) {
      expect(point.dx, inInclusiveRange(0, 360));
      expect(point.dy, inInclusiveRange(0, 1));
    }
  });
}
