import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/notch_shape.dart';
import 'package:quaky/src/quaky_surface.dart';

void main() {
  const contentKey = Key('content');

  Widget buildSurface({
    required double progress,
    required double windowHeight,
  }) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 360,
          height: windowHeight,
          child: QuakySurface(
            animation: AlwaysStoppedAnimation(progress),
            backgroundColor: const Color(0xFFFFFFFF),
            child: const ColoredBox(color: Color(0xFF000000), key: contentKey),
          ),
        ),
      ),
    );
  }

  testWidgets('clips the surface with the notch shape', (tester) async {
    await tester.pumpWidget(buildSurface(progress: 1, windowHeight: 480));

    final clipPath = tester.widget<ClipPath>(find.byType(ClipPath));
    expect(clipPath.clipper, isA<NotchClipper>());
  });

  testWidgets('lays out content at the expanded size while clipped', (
    tester,
  ) async {
    await tester.pumpWidget(buildSurface(progress: 0, windowHeight: 1));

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
    await tester.pumpWidget(buildSurface(progress: 0.5, windowHeight: 240));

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

  testWidgets('scales to match overshoot at the expanded end', (tester) async {
    await tester.pumpWidget(buildSurface(progress: 1.04, windowHeight: 499));

    expect(
      tester.widget<ImageFiltered>(find.byType(ImageFiltered)).enabled,
      isFalse,
    );
    final transform = tester.widget<Transform>(
      find.descendant(
        of: find.byType(QuakySurface),
        matching: find.byType(Transform),
      ),
    );
    expect(transform.transform.storage[5], closeTo(1.04, 1e-6));
  });
}
