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
}
