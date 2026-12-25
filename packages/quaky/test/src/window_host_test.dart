import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/quaky.dart';

void main() {
  group('QuakyWindowHost', () {
    test('rejects non-positive or non-finite size during construction', () {
      final invalidSizes = [
        Size.zero,
        const Size(-1, 32),
        const Size(360, -1),
        const Size(double.nan, 32),
        const Size(360, double.nan),
        const Size(double.infinity, 32),
        const Size(360, double.infinity),
      ];

      for (final size in invalidSizes) {
        expect(() => QuakyWindowHost(size: size), throwsArgumentError);
      }
    });
  });
}
