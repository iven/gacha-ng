import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';

import 'host_ticker_provider.dart';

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
