import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/notch_shape.dart';
import 'package:quaky/src/quaky_surface.dart';
import 'package:quaky/src/window_bounds.dart';
import 'package:quaky/src/window_shadow.dart';
import 'package:quaky/src/window_transition.dart';

void main() {
  const contentKey = Key('content');
  const windowKey = Key('window');
  final fixedWindowHeight = maxTransitionSize(
    expanded: expandedWindowSize,
    collapsed: collapsedWindowSize,
  ).height.ceilToDouble();

  double expandCurvePeak() {
    var peak = 0.0;
    for (var i = 0; i <= 1000; i++) {
      final value = expandCurve.transform(i / 1000);
      if (value > peak) {
        peak = value;
      }
    }
    return peak;
  }

  Widget buildSurface({
    required double progress,
    ValueListenable<NotchShadowStyle>? shadowStyle,
  }) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Center(
        child: SizedBox(
          key: windowKey,
          width: expandedWindowSize.width,
          height: fixedWindowHeight,
          child: QuakySurface(
            animation: AlwaysStoppedAnimation(progress),
            shadowStyle:
                shadowStyle ??
                ValueNotifier<NotchShadowStyle>((opacity: 0, blurRadius: 10)),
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
      expect(tester.getSize(clipFinder), const Size(480, 360));
      final windowTopLeft = tester.getTopLeft(find.byKey(windowKey));
      expect(tester.getTopLeft(clipFinder), windowTopLeft);
      expect(tester.getSize(find.byKey(contentKey)), const Size(450, 345));
      expect(
        tester.getTopLeft(find.byKey(contentKey)),
        windowTopLeft + const Offset(15, 0),
      );
    },
  );

  testWidgets('shrinks the surface height with progress while laying out at '
      'the expanded size', (tester) async {
    await tester.pumpWidget(buildSurface(progress: 0));

    expect(tester.getSize(find.byType(ClipPath)), const Size(480, 1));
    expect(
      tester.getTopLeft(find.byType(ClipPath)),
      tester.getTopLeft(find.byKey(windowKey)),
    );
    expect(tester.getSize(find.byKey(contentKey)), const Size(450, 345));
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0xFFFFFFFF),
      ),
      findsNothing,
    );
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0x00000000),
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

    expect(tester.getSize(find.byType(ClipPath)), const Size(480, 180.5));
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
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0xFFFFFFFF),
      ),
      findsOneWidget,
    );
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
    final progress = expandCurvePeak();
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

  testWidgets('draws the shadow in Flutter', (tester) async {
    final style = ValueNotifier<NotchShadowStyle>((opacity: 0, blurRadius: 10));
    await tester.pumpWidget(buildSurface(progress: 1, shadowStyle: style));
    expect(find.byType(CustomPaint), findsNothing);

    style.value = (opacity: 0.5, blurRadius: 10);
    await tester.pump();
    expect(find.byType(CustomPaint), findsOneWidget);
    expect(tester.getSize(find.byType(CustomPaint)), const Size(480, 360));

    style.value = (opacity: 0, blurRadius: 10);
    await tester.pump();
    expect(find.byType(CustomPaint), findsNothing);

    style.value = (opacity: 0.8, blurRadius: 20);
    await tester.pumpWidget(buildSurface(progress: 0, shadowStyle: style));
    expect(find.byType(CustomPaint), findsOneWidget);
    expect(tester.getSize(find.byType(CustomPaint)), const Size(480, 1));
  });

  testWidgets('lays out the shadow without a Directionality ancestor', (
    tester,
  ) async {
    final style = ValueNotifier<NotchShadowStyle>((
      opacity: 0.5,
      blurRadius: 10,
    ));
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: expandedWindowSize.width,
          height: fixedWindowHeight,
          child: QuakySurface(
            animation: const AlwaysStoppedAnimation(1),
            shadowStyle: style,
            backgroundColor: const Color(0xFFFFFFFF),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CustomPaint), findsOneWidget);
  });
}
