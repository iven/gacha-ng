import 'dart:ui';

import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/notch_shape.dart';
import 'package:quaky/src/surface_geometry.dart';

void main() {
  const panel = Size(960, 540);

  test('derives the card size from the content and notch padding', () {
    final geometry = SurfaceGeometry(
      panelSize: panel,
      contentSize: const Size(480, 300),
    );

    expect(notchContentPadding, const EdgeInsets.fromLTRB(30, 0, 30, 15));
    expect(geometry.expandedShapeSize, const Size(540, 315));
    expect(geometry.horizontalOffset, 210);
  });

  test('animates the card height while keeping the expanded width', () {
    final geometry = SurfaceGeometry(
      panelSize: panel,
      contentSize: const Size(480, 300),
    );

    expect(geometry.shapeSizeAt(0), const Size(540, collapsedHeight));
    expect(geometry.shapeSizeAt(0.5).width, 540);
    expect(
      geometry.shapeSizeAt(0.5).height,
      closeTo(collapsedHeight + (315 - collapsedHeight) * 0.5, 1e-9),
    );
    expect(geometry.shapeSizeAt(1), const Size(540, 315));
    expect(
      geometry.shapeSizeAt(1.04).height,
      closeTo(collapsedHeight + (315 - collapsedHeight) * 1.04, 1e-9),
    );
  });

  test('smaller content yields a smaller centered card', () {
    final geometry = SurfaceGeometry(
      panelSize: panel,
      contentSize: const Size(320, 200),
    );

    expect(geometry.expandedShapeSize, const Size(380, 215));
    expect(geometry.horizontalOffset, 290);
  });

  test('has no shape before the content is measured', () {
    final geometry = SurfaceGeometry(panelSize: panel);

    expect(geometry.isMeasured, isFalse);
    expect(geometry.contentSize, isNull);
    expect(geometry.expandedShapeSize, Size.zero);
    expect(geometry.shapeSizeAt(1), Size.zero);
    expect(geometry.horizontalOffset, 0);
    expect(geometry.shapeContains(const Offset(480, 10), 1), isFalse);
  });

  test('max content size subtracts the notch padding', () {
    final geometry = SurfaceGeometry(panelSize: panel);

    expect(geometry.maxContentSize, const Size(900, 525));
  });

  test('shapeContains covers only the centered card shape', () {
    final geometry = SurfaceGeometry(
      panelSize: panel,
      contentSize: const Size(480, 300),
    );
    final left = geometry.horizontalOffset;

    expect(geometry.shapeContains(Offset(left + 270, 100), 1), isTrue);
    expect(geometry.shapeContains(const Offset(20, 100), 1), isFalse);
    expect(geometry.shapeContains(Offset(left - 10, 100), 1), isFalse);
    expect(geometry.shapeContains(Offset(left + 270, 325), 1), isFalse);
    expect(geometry.shapeContains(Offset(left + 270, 100), 0), isFalse);
  });

  test('writeContentSize is silent until flushed after the frame', () {
    var notifications = 0;
    final geometry = SurfaceGeometry(panelSize: panel);
    geometry.addListener(() => notifications++);

    expect(geometry.writeContentSize(const Size(480, 300)), isTrue);
    expect(geometry.isMeasured, isTrue);
    expect(geometry.expandedShapeSize, const Size(540, 315));
    expect(notifications, 0);

    expect(geometry.writeContentSize(const Size(480, 300)), isFalse);
    geometry.flushContentSizeChange();
    expect(notifications, 1);

    geometry.flushContentSizeChange();
    expect(notifications, 1);

    geometry.updatePanelSize(const Size(1280, 720));
    expect(notifications, 2);
    expect(geometry.panelSize, const Size(1280, 720));
  });
}
