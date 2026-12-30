import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'window_bounds.dart';

const double _contentSafeArea = 15;
const double _topCornerRadius = 15;
const double _bottomCornerRadius = 20;
const int _outlineSegmentsPerCurve = 8;

/// Matches DynamicNotchKit's expanded content `safeAreaInset`. The current
/// value equals `_topCornerRadius`, but layout spacing and outline geometry
/// stay independent.
const EdgeInsets notchContentPadding = EdgeInsets.fromLTRB(
  _contentSafeArea,
  0,
  _contentSafeArea,
  _contentSafeArea,
);

typedef _NotchSegment = ({Offset? control, Offset end});

double notchHeightForProgress(double progress) {
  return collapsedWindowSize.height +
      (expandedWindowSize.height - collapsedWindowSize.height) * progress;
}

List<_NotchSegment> _notchSegments(Size size) {
  final width = size.width;
  final height = size.height;
  final scale = math.min(
    1.0,
    height / (_topCornerRadius + _bottomCornerRadius),
  );
  final top = _topCornerRadius * scale;
  final bottom = _bottomCornerRadius * scale;
  return [
    (control: Offset(top, 0), end: Offset(top, top)),
    (control: null, end: Offset(top, height - bottom)),
    (control: Offset(top, height), end: Offset(top + bottom, height)),
    (control: null, end: Offset(width - top - bottom, height)),
    (
      control: Offset(width - top, height),
      end: Offset(width - top, height - bottom),
    ),
    (control: null, end: Offset(width - top, top)),
    (control: Offset(width - top, 0), end: Offset(width, 0)),
  ];
}

/// Builds the DynamicNotchKit notch outline fitted to [size].
///
/// The corner radii shrink proportionally when [size] is shorter than their
/// sum, keeping the outline free of self-intersections at intermediate window
/// heights.
Path notchPath(Size size) {
  final path = Path()..moveTo(0, 0);
  for (final segment in _notchSegments(size)) {
    final control = segment.control;
    final end = segment.end;
    if (control == null) {
      path.lineTo(end.dx, end.dy);
    } else {
      path.quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);
    }
  }
  return path..close();
}

/// Samples the same contour as [notchPath] into a closed polygon.
List<Offset> notchOutline(Size size) {
  final points = <Offset>[Offset.zero];
  for (final segment in _notchSegments(size)) {
    final control = segment.control;
    final end = segment.end;
    if (control == null) {
      points.add(end);
      continue;
    }
    final start = points.last;
    for (var step = 1; step <= _outlineSegmentsPerCurve; step++) {
      final t = step / _outlineSegmentsPerCurve;
      final u = 1 - t;
      points.add(start * (u * u) + control * (2 * u * t) + end * (t * t));
    }
  }
  return points;
}

class NotchClipper extends CustomClipper<Path> {
  const NotchClipper();

  @override
  Path getClip(Size size) => notchPath(size);

  @override
  bool shouldReclip(NotchClipper oldClipper) => false;
}
