import 'dart:ui';

import 'package:flutter/widgets.dart' show EdgeInsets;
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/notch_shape.dart';
import 'package:quaky/src/surface_geometry.dart';
import 'package:quaky/src/window_shadow.dart';
import 'package:quaky/src/window_transition.dart';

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
      geometry.shapeSizeAt(expandPeak).height,
      closeTo(collapsedHeight + (315 - collapsedHeight) * expandPeak, 1e-9),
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

  test('max content size reserves padding, shadow and expand overshoot', () {
    final geometry = SurfaceGeometry(panelSize: panel);
    final maxContent = geometry.maxContentSize;

    expect(shadowReach, 23);
    expect(maxContent.width, panel.width - 60 - 2 * shadowReach);
    expect(
      maxContent.height,
      closeTo(
        collapsedHeight +
            (panel.height - shadowReach - collapsedHeight) / expandPeak -
            notchContentPadding.vertical,
        1e-9,
      ),
    );

    final maxGeometry = SurfaceGeometry(
      panelSize: panel,
      contentSize: maxContent,
    );
    final peak = maxGeometry.shapeSizeAt(expandPeak);
    expect(peak.width + 2 * shadowReach, lessThanOrEqualTo(panel.width));
    expect(peak.height + shadowReach, lessThanOrEqualTo(panel.height));
    expect(maxGeometry.horizontalOffset - shadowReach, greaterThanOrEqualTo(0));
    expect(
      maxGeometry.horizontalOffset + peak.width + shadowReach,
      lessThanOrEqualTo(panel.width),
    );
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
