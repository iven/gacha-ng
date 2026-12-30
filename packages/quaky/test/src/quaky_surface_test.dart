import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/notch_shape.dart';
import 'package:quaky/src/quaky_surface.dart';
import 'package:quaky/src/window_bounds.dart';

void main() {
  const contentKey = Key('content');
  const windowKey = Key('window');
  const fixedWindowHeight = 499.0;

  Widget buildSurface({required double progress}) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          key: windowKey,
          width: expandedWindowSize.width,
          height: fixedWindowHeight,
          child: QuakySurface(
            animation: AlwaysStoppedAnimation(progress),
            backgroundColor: const Color(0xFFFFFFFF),
            child: const ColoredBox(color: Color(0xFF000000), key: contentKey),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'clips the surface with the notch shape inside the fixed window',
    (tester) async {
      await tester.pumpWidget(buildSurface(progress: 1));

      final clipFinder = find.byType(ClipPath);
      final clipPath = tester.widget<ClipPath>(clipFinder);
      expect(clipPath.clipper, isA<NotchClipper>());
      expect(tester.getSize(clipFinder), const Size(360, 480));
      expect(
        tester.getTopLeft(clipFinder),
        tester.getTopLeft(find.byKey(windowKey)),
      );
    },
  );

  testWidgets('shrinks the surface height with progress while laying out at '
      'the expanded size', (tester) async {
    await tester.pumpWidget(buildSurface(progress: 0));

    expect(tester.getSize(find.byType(ClipPath)), const Size(360, 1));
    expect(
      tester.getTopLeft(find.byType(ClipPath)),
      tester.getTopLeft(find.byKey(windowKey)),
    );
    expect(tester.getSize(find.byKey(contentKey)), const Size(360, 480));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0xFFFFFFFF),
      ),
      findsOneWidget,
    );
    final opacity = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(QuakySurface),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, 0);
  });

  testWidgets('fades, blurs and scales content with transition progress', (
    tester,
  ) async {
    await tester.pumpWidget(buildSurface(progress: 0.5));

    expect(tester.getSize(find.byType(ClipPath)), const Size(360, 240.5));
    expect(find.byType(ImageFiltered), findsOneWidget);
    expect(
      tester.widget<ImageFiltered>(find.byType(ImageFiltered)).enabled,
      isTrue,
    );
    final opacity = tester.widget<Opacity>(
      find.descendant(
        of: find.byType(QuakySurface),
        matching: find.byType(Opacity),
      ),
    );
    expect(opacity.opacity, 0.5);
    final transform = tester.widget<Transform>(
      find.descendant(
        of: find.byType(QuakySurface),
        matching: find.byType(Transform),
      ),
    );
    expect(transform.transform.storage[5], closeTo(0.8, 1e-6));
  });

  testWidgets('fits the overshoot peak inside the fixed window', (
    tester,
  ) async {
    const progress = 1.0395;
    await tester.pumpWidget(buildSurface(progress: progress));

    expect(
      tester.widget<ImageFiltered>(find.byType(ImageFiltered)).enabled,
      isFalse,
    );
    expect(
      tester.getSize(find.byType(ClipPath)).height,
      closeTo(notchHeightForProgress(progress), 1e-6),
    );
    expect(
      tester.getSize(find.byType(ClipPath)).height,
      lessThanOrEqualTo(fixedWindowHeight),
    );
    final transform = tester.widget<Transform>(
      find.descendant(
        of: find.byType(QuakySurface),
        matching: find.byType(Transform),
      ),
    );
    expect(transform.transform.storage[5], closeTo(progress, 1e-6));
  });
}
