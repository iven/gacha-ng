import 'dart:math' as math;
import 'dart:ui' show Canvas, Color, MaskFilter, BlurStyle, Size, lerpDouble;

import 'package:flutter/widgets.dart';

import 'host_ticker_provider.dart';
import 'notch_shape.dart';

const Duration _hoverDuration = Duration(milliseconds: 500);
const Curve _hoverCurve = Curves.easeInOutQuad;

typedef NotchShadowStyle = ({double opacity, double blurRadius});

NotchShadowStyle notchShadow({
  required double progress,
  required double hoverAmount,
}) {
  final p = progress > 1 ? 1.0 : progress;
  return (
    opacity: lerpDouble(0.5 * p, 0.8, hoverAmount)!,
    blurRadius: lerpDouble(10, 20, hoverAmount)!,
  );
}

class WindowShadowController {
  WindowShadowController({required double progress, required this.style}) {
    _progress = progress;
    _hoverController = AnimationController(
      vsync: const HostTickerProvider(),
      duration: _hoverDuration,
    );
    _hoverAmount = CurvedAnimation(
      parent: _hoverController,
      curve: _hoverCurve,
      reverseCurve: _hoverCurve.flipped,
    )..addListener(_apply);
    _apply();
  }

  final ValueNotifier<NotchShadowStyle> style;
  late final AnimationController _hoverController;
  late final CurvedAnimation _hoverAmount;
  double _progress = 0;

  void updateProgress(double progress) {
    _progress = progress;
    _apply();
  }

  void setHovering(bool hovering) {
    if (hovering) {
      _hoverController.forward();
    } else {
      _hoverController.reverse();
    }
  }

  void dispose() {
    _hoverAmount.dispose();
    _hoverController.dispose();
  }

  void _apply() {
    final next = notchShadow(
      progress: _progress,
      hoverAmount: _hoverAmount.value,
    );
    if (style.value != next) {
      style.value = next;
    }
  }
}

/// Gaussian sigma approximated by the shadow mask blur: three box-blur passes
/// of radius ceil(blurRadius / 3).
double shadowSigma(double blurRadius) {
  final radius = (blurRadius / 3).ceil();
  return math.sqrt(radius * (radius + 1));
}

/// How far the hover shadow can spread outside the notch outline: 3σ of the
/// largest blur radius, rounded up.
final double shadowReach = (3 * shadowSigma(20)).ceilToDouble();

/// Paints the Flutter-drawn shadow around the notch outline.
class NotchShadowPainter extends CustomPainter {
  const NotchShadowPainter({required this.opacity, required this.blurRadius});

  final double opacity;
  final double blurRadius;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      notchPath(size),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          shadowSigma(blurRadius),
        ),
    );
  }

  @override
  bool shouldRepaint(covariant NotchShadowPainter oldDelegate) {
    return oldDelegate.opacity != opacity ||
        oldDelegate.blurRadius != blurRadius;
  }
}
