import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/quaky_surface.dart';
import 'package:quaky/src/surface_geometry.dart';
import 'package:quaky/src/window_shadow.dart';

const _panelSize = Size(960, 540);
const _contentKey = Key('content');
const _panelKey = Key('panel');

Future<ui.Image> _capture(WidgetTester tester) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_panelKey),
  );
  final image = await tester.runAsync<ui.Image>(() => boundary.toImage());
  return image!;
}

Future<Color> _pixelAt(
  WidgetTester tester,
  ui.Image image,
  int x,
  int y,
) async {
  final color = await tester.runAsync<Color>(() async {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final bytes = data!.buffer.asUint8List();
    final i = (y * image.width + x) * 4;
    return Color.fromARGB(bytes[i + 3], bytes[i], bytes[i + 1], bytes[i + 2]);
  });
  return color!;
}

void main() {
  Future<void> setViewport(WidgetTester tester) async {
    tester.view.physicalSize = _panelSize;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget buildSurface({
    required SurfaceGeometry geometry,
    double progress = 1,
    NotchShadowStyle shadow = (opacity: 0, blurRadius: 10),
    Widget? child,
  }) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: RepaintBoundary(
        key: _panelKey,
        child: QuakySurface(
          animation: AlwaysStoppedAnimation(progress),
          shadowStyle: ValueNotifier(shadow),
          geometry: geometry,
          backgroundColor: const Color(0xFFFFFFFF),
          child: child ?? const SizedBox(width: 480, height: 300),
        ),
      ),
    );
  }

  testWidgets('sizes the card from the content and centers it in the panel', (
    tester,
  ) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        child: const SizedBox(key: _contentKey, width: 480, height: 300),
      ),
    );

    expect(geometry.contentSize, const Size(480, 300));
    expect(geometry.expandedShapeSize, const Size(540, 315));
    expect(geometry.horizontalOffset, 210);
    expect(tester.getSize(find.byKey(_contentKey)), const Size(480, 300));
    expect(tester.getTopLeft(find.byKey(_contentKey)), const Offset(240, 0));
  });

  testWidgets('uses the padding around smaller content', (tester) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        child: const SizedBox(key: _contentKey, width: 320, height: 200),
      ),
    );

    expect(geometry.expandedShapeSize, const Size(380, 215));
    expect(geometry.horizontalOffset, 290);
    expect(tester.getTopLeft(find.byKey(_contentKey)), const Offset(320, 0));
  });

  testWidgets('constrains content to the maximum content size', (tester) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        child: const SizedBox(key: _contentKey, width: 2000, height: 2000),
      ),
    );

    expect(geometry.contentSize!.width, geometry.maxContentSize.width);
    expect(
      geometry.contentSize!.height,
      closeTo(geometry.maxContentSize.height, 1e-6),
    );
    expect(tester.getSize(find.byKey(_contentKey)), geometry.contentSize);
  });

  testWidgets('updates the card when the content size changes while expanded', (
    tester,
  ) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    final contentSize = ValueNotifier(const Size(200, 150));
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: contentSize,
        builder: (context, size, _) => buildSurface(
          geometry: geometry,
          child: SizedBox(
            key: _contentKey,
            width: size.width,
            height: size.height,
          ),
        ),
      ),
    );
    expect(geometry.expandedShapeSize, const Size(260, 165));

    contentSize.value = const Size(320, 200);
    await tester.pump();

    expect(geometry.expandedShapeSize, const Size(380, 215));
    final image = await _capture(tester);
    // Inside the new card on the right, outside the old card width.
    final pixel = await _pixelAt(tester, image, 640, 100);
    expect(pixel.a, 1);
  });

  testWidgets('clips to the animated height at intermediate progress', (
    tester,
  ) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        progress: 0.5,
        child: const SizedBox(key: _contentKey, width: 480, height: 300),
      ),
    );
    final height = 1 + (315 - 1) * 0.5;

    final image = await _capture(tester);
    final inside = await _pixelAt(tester, image, 480, (height - 2).floor());
    final outside = await _pixelAt(tester, image, 480, (height + 2).ceil());
    expect(inside, const Color(0xFFFFFFFF));
    expect(outside.a, 0);
  });

  testWidgets('draws collapsed primer pixel before and after measuring', (
    tester,
  ) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        progress: 0,
        child: const SizedBox(key: _contentKey, width: 480, height: 300),
      ),
    );
    expect(geometry.isMeasured, isTrue);
    var image = await _capture(tester);
    var pixel = await _pixelAt(tester, image, 0, 0);
    expect(pixel.a, closeTo(1 / 255, 1e-6));

    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        progress: 0,
        child: const SizedBox(key: _contentKey, width: 480, height: 300),
      ),
    );
    image = await _capture(tester);
    pixel = await _pixelAt(tester, image, 0, 0);
    expect(pixel.a, closeTo(1 / 255, 1e-6));
  });

  testWidgets('lays out without a Directionality ancestor', (tester) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      RepaintBoundary(
        key: _panelKey,
        child: QuakySurface(
          animation: const AlwaysStoppedAnimation(1),
          shadowStyle: ValueNotifier((opacity: 0.5, blurRadius: 10)),
          geometry: geometry,
          backgroundColor: const Color(0xFFFFFFFF),
          child: const SizedBox(width: 200, height: 150),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(geometry.expandedShapeSize, const Size(260, 165));
  });

  testWidgets('draws the shadow outside the card without clipping it', (
    tester,
  ) async {
    await setViewport(tester);
    final geometry = SurfaceGeometry(panelSize: _panelSize);
    await tester.pumpWidget(
      buildSurface(
        geometry: geometry,
        child: const SizedBox(key: _contentKey, width: 200, height: 150),
        shadow: (opacity: 0.5, blurRadius: 10),
      ),
    );

    final image = await _capture(tester);
    // Card is 260x165 centered at x=350; sample just outside its edges.
    final below = await _pixelAt(tester, image, 480, 170);
    final left = await _pixelAt(tester, image, 360, 100);
    final far = await _pixelAt(tester, image, 10, 300);
    expect(below.a, greaterThan(0));
    expect(left.a, greaterThan(0));
    expect(far.a, 0);
  });
}
