import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' as native;

import 'host_ticker_provider.dart';

const Duration _hoverDuration = Duration(milliseconds: 400);
const Curve _hoverCurve = Curves.easeOutCubic;

({double opacity, double blurRadius}) notchShadow({
  required double progress,
  required double hoverAmount,
}) {
  final p = clampDouble(progress, 0, 1);
  final h = clampDouble(hoverAmount, 0, 1);
  return (
    opacity: lerpDouble(0.5 * p, 0.8, h)!,
    blurRadius: lerpDouble(10, 20, h)!,
  );
}

class WindowShadowController {
  WindowShadowController(this._window, {required double progress}) {
    _progress = progress;
    final shadow = native.WindowShadow.create();
    if (shadow == null) {
      throw StateError('Failed to create native window shadow.');
    }
    if (!shadow.setOffset(const native.Point(x: 0, y: 0))) {
      shadow.dispose();
      throw StateError('Failed to set native window shadow offset.');
    }
    _shadow = shadow;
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

  final native.Window _window;
  late final native.WindowShadow _shadow;
  late final AnimationController _hoverController;
  late final CurvedAnimation _hoverAmount;
  double _progress = 0;
  int? _appliedAlpha;
  double? _appliedRadius;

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

  void _apply() {
    final style = notchShadow(
      progress: _progress,
      hoverAmount: _hoverAmount.value,
    );
    final alpha = (style.opacity * 255).round();
    final radius = style.blurRadius;
    if (alpha == _appliedAlpha && radius == _appliedRadius) return;

    _shadow.color = native.Color(r: 0, g: 0, b: 0, a: alpha);
    if (!_shadow.setBlurRadius(radius)) {
      throw StateError('Failed to set native window shadow blur radius.');
    }
    if (!_window.setCustomShadow(_shadow)) {
      throw StateError('Failed to apply native window shadow.');
    }
    _appliedAlpha = alpha;
    _appliedRadius = radius;
  }
}
