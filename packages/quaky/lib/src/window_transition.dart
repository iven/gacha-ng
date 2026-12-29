import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'window_bounds.dart';

const Duration _duration = Duration(milliseconds: 400);
const Curve _expandCurve = Cubic(0.175, 0.885, 0.32, 1.15);
const Curve _collapseCurve = Curves.easeOutCubic;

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
      curve: _expandCurve,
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
      final bounds = Rect.lerp(
        _geometry.collapsed,
        _geometry.expanded,
        animation.value,
      )!;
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
