import 'package:flutter/widgets.dart';

const double _topCornerRadius = 15;
const double _bottomCornerRadius = 20;

/// Builds the DynamicNotchKit notch outline fitted to [size].
Path notchPath(Size size) {
  final width = size.width;
  final height = size.height;
  return Path()
    ..moveTo(0, 0)
    ..quadraticBezierTo(_topCornerRadius, 0, _topCornerRadius, _topCornerRadius)
    ..lineTo(_topCornerRadius, height - _bottomCornerRadius)
    ..quadraticBezierTo(
      _topCornerRadius,
      height,
      _topCornerRadius + _bottomCornerRadius,
      height,
    )
    ..lineTo(width - _topCornerRadius - _bottomCornerRadius, height)
    ..quadraticBezierTo(
      width - _topCornerRadius,
      height,
      width - _topCornerRadius,
      height - _bottomCornerRadius,
    )
    ..lineTo(width - _topCornerRadius, _topCornerRadius)
    ..quadraticBezierTo(width - _topCornerRadius, 0, width, 0)
    ..close();
}

class NotchClipper extends CustomClipper<Path> {
  const NotchClipper();

  @override
  Path getClip(Size size) => notchPath(size);

  @override
  bool shouldReclip(NotchClipper oldClipper) => false;
}
