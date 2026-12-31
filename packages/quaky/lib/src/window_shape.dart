import 'package:nativeapi/nativeapi.dart' as native;

import 'notch_shape.dart';
import 'surface_geometry.dart';

/// Applies the shared notch outline as the window's native input shape.
class WindowShapeController {
  WindowShapeController(
    this._window,
    this._geometry, {
    required double progress,
  }) : _progress = progress {
    if (!native.Window.isInputShapeSupported()) {
      throw UnsupportedError(
        'Native input shapes are not supported on this platform.',
      );
    }
    _apply(progress);
    _window.addListener(_handleWindowEvent);
  }

  final native.Window _window;
  final SurfaceGeometry _geometry;
  double _progress;

  void update(double progress) {
    _progress = progress;
    _apply(progress);
  }

  void updateGeometry() {
    _apply(_progress);
  }

  void _apply(double progress) {
    if (!_geometry.isMeasured) return;
    final shape = native.WindowShape.create();
    if (shape == null) {
      throw StateError('Failed to create native window shape.');
    }
    try {
      final size = _geometry.shapeSizeAt(progress);
      final offsetX = _geometry.horizontalOffset;
      for (final point in notchOutline(size)) {
        shape.addPoint(native.Point(x: point.dx + offsetX, y: point.dy));
      }
      if (!_window.setInputShape(shape)) {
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
