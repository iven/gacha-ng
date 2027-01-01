import 'package:flutter/widgets.dart';

import 'host_ticker_provider.dart';

const Duration _duration = Duration(milliseconds: 400);
const Cubic expandCurve = Cubic(0.175, 0.885, 0.32, 1.15);
const Curve _collapseCurve = Curves.easeOutCubic;

/// Animates the expand and collapse transition.
class WindowTransition {
  WindowTransition({required this.onCompleted, required this.onDismissed}) {
    _controller = AnimationController(
      vsync: const HostTickerProvider(),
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
    if (_controller.isCompleted) {
      onCompleted();
      return;
    }
    _controller.forward();
  }

  void collapse() {
    if (_controller.isDismissed) {
      onDismissed();
      return;
    }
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
