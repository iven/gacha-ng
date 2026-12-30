import 'dart:io';
import 'dart:ui' show Size;

import 'package:nativeapi/nativeapi.dart' as native;

import 'notch_shape.dart';
import 'window_bounds.dart';

/// Applies the shared notch outline as the window's native shape.
class WindowShapeController {
  WindowShapeController(this._window, {required double progress})
    : _progress = progress {
    _validatePlatform();
    _apply(progress);
    _window.addListener(_handleWindowEvent);
  }

  final native.Window _window;
  double _progress;

  void update(double progress) {
    _progress = progress;
    _apply(progress);
  }

  void _validatePlatform() {
    final supported = Platform.isLinux
        ? native.Window.isInputShapeSupported()
        : native.Window.isShapeSupported();
    if (!supported) {
      throw UnsupportedError(
        'Native window shapes are not supported on this platform.',
      );
    }
  }

  void _apply(double progress) {
    final shape = native.WindowShape.create();
    if (shape == null) {
      throw StateError('Failed to create native window shape.');
    }
    try {
      final size = Size(
        expandedWindowSize.width,
        notchHeightForProgress(progress),
      );
      for (final point in notchOutline(size)) {
        if (!shape.addPoint(native.Point(x: point.dx, y: point.dy))) {
          throw StateError('Failed to add point to native window shape.');
        }
      }
      final applied = Platform.isLinux
          ? _window.setInputShape(shape)
          : _window.setShape(shape);
      if (!applied) {
        throw StateError('Failed to apply native window shape.');
      }
    } finally {
      shape.dispose();
    }
  }

  void _handleWindowEvent(native.WindowEvent event) {
    if (event is native.WindowScaleFactorChangedEvent) {
      _apply(_progress);
    }
  }
}
