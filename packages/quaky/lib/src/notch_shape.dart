import 'dart:math' as math;

import 'package:flutter/widgets.dart';

const double _topCornerRadius = 15;
const double _bottomCornerRadius = 20;

/// Builds the DynamicNotchKit notch outline fitted to [size].
///
/// The corner radii shrink proportionally when [size] is shorter than their
/// sum, keeping the outline free of self-intersections at intermediate window
/// heights.
Path notchPath(Size size) {
  final width = size.width;
  final height = size.height;
  final scale = math.min(
    1.0,
    height / (_topCornerRadius + _bottomCornerRadius),
  );
  final top = _topCornerRadius * scale;
  final bottom = _bottomCornerRadius * scale;
  return Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(top, 0, top, top)
    ..lineTo(top, height - bottom)
    ..quadraticBezierTo(top, height, top + bottom, height)
    ..lineTo(width - top - bottom, height)
    ..quadraticBezierTo(width - top, height, width - top, height - bottom)
    ..lineTo(width - top, top)
    ..quadraticBezierTo(width - top, 0, width, 0)
    ..close();
}

class NotchClipper extends CustomClipper<Path> {
  const NotchClipper();

  @override
  Path getClip(Size size) => notchPath(size);

  @override
  bool shouldReclip(NotchClipper oldClipper) => false;
}
