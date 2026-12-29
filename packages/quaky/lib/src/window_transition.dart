import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'window_bounds.dart';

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

Rect _boundsAt(WindowGeometry geometry, double t) {
  return Rect.lerp(geometry.collapsed, geometry.expanded, t)!;
}

/// Largest bounds [WindowTransition] can produce while animating [geometry].
Rect maxTransitionBounds(WindowGeometry geometry) {
  return _boundsAt(geometry, _expandPeak);
}

class _HostTickerProvider implements TickerProvider {
  const _HostTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

/// Animates between the collapsed and expanded window bounds.
class WindowTransition {
  WindowTransition({
    required this.applyBounds,
    required this.onCompleted,
    required this.onDismissed,
  }) {
    _controller = AnimationController(
      vsync: const _HostTickerProvider(),
      duration: _duration,
    )..addStatusListener(_handleStatus);
    animation = CurvedAnimation(
      parent: _controller,
      curve: expandCurve,
      reverseCurve: _collapseCurve.flipped,
    )..addListener(_scheduleBounds);
  }

  final void Function(Rect bounds) applyBounds;
  final VoidCallback onCompleted;
  final VoidCallback onDismissed;

  late final AnimationController _controller;
  late final CurvedAnimation animation;

  late WindowGeometry _geometry;
  bool _boundsScheduled = false;
  bool _applyingBounds = false;
  bool _applyFinalBounds = false;

  void expand(WindowGeometry geometry) {
    _geometry = geometry;
    _controller.forward();
  }

  void collapse(WindowGeometry geometry) {
    _geometry = geometry;
    _controller.reverse();
  }

  // Resizing the window on Windows pumps Flutter's resize frame synchronously,
  // so it must run from the event loop after the current frame finishes.
  void _scheduleBounds() {
    if (_boundsScheduled || _applyingBounds) {
      return;
    }
    _boundsScheduled = true;
    Timer.run(_applyPendingBounds);
  }

  void _applyPendingBounds() {
    _boundsScheduled = false;
    do {
      _applyFinalBounds = false;
      final bounds = _boundsAt(_geometry, animation.value);
      _applyingBounds = true;
      try {
        applyBounds(bounds);
      } finally {
        _applyingBounds = false;
      }
    } while (_applyFinalBounds);
  }

  void _handleStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed &&
        status != AnimationStatus.dismissed) {
      return;
    }
    if (_applyingBounds) {
      _applyFinalBounds = true;
    } else {
      _scheduleBounds();
    }
    if (status == AnimationStatus.completed) {
      onCompleted();
    } else {
      onDismissed();
    }
  }
}
