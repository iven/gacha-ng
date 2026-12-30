import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const Duration _duration = Duration(milliseconds: 400);
const Cubic expandCurve = Cubic(0.175, 0.885, 0.32, 1.15);
const Curve _collapseCurve = Curves.easeOutCubic;

double _cubicValue(double p1, double p2, double t) {
  final u = 1 - t;
  return 3 * p1 * u * u * t + 3 * p2 * u * t * t + t * t * t;
}

double _cubicPeak(Cubic curve) {
  // y(t) = 3b(1-t)^2 t + 3d(1-t)t^2 + t^3, so y'(t) is a quadratic.
  final a = 3 * (3 * curve.b - 3 * curve.d + 1);
  final b = 6 * (curve.d - 2 * curve.b);
  final c = 3 * curve.b;
  final candidates = <double>[];
  if (a == 0) {
    if (b != 0) {
      candidates.add(-c / b);
    }
  } else {
    final discriminant = b * b - 4 * a * c;
    if (discriminant >= 0) {
      final root = math.sqrt(discriminant);
      candidates
        ..add((-b - root) / (2 * a))
        ..add((-b + root) / (2 * a));
    }
  }
  var peak = 1.0;
  for (final t in candidates) {
    if (t > 0 && t < 1) {
      final value = _cubicValue(curve.b, curve.d, t);
      if (value > peak) {
        peak = value;
      }
    }
  }
  return peak;
}

final double _expandPeak = _cubicPeak(expandCurve);

/// Largest window size [expandCurve] can reach while animating between
/// [collapsed] and [expanded].
Size maxTransitionSize({required Size expanded, required Size collapsed}) {
  return Size.lerp(collapsed, expanded, _expandPeak)!;
}

class _HostTickerProvider implements TickerProvider {
  const _HostTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

/// Animates the expand and collapse transition.
class WindowTransition {
  WindowTransition({required this.onCompleted, required this.onDismissed}) {
    _controller = AnimationController(
      vsync: const _HostTickerProvider(),
      duration: _duration,
    )..addStatusListener(_handleStatus);
    animation = CurvedAnimation(
      parent: _controller,
      curve: expandCurve,
      reverseCurve: _collapseCurve.flipped,
    );
  }

  final VoidCallback onCompleted;
  final VoidCallback onDismissed;

  late final AnimationController _controller;
  late final CurvedAnimation animation;

  void expand() {
    _controller.forward();
  }

  void collapse() {
    _controller.reverse();
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      onCompleted();
    } else if (status == AnimationStatus.dismissed) {
      onDismissed();
    }
  }
}
