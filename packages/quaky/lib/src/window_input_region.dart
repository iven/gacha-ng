import 'dart:io';
import 'dart:ui' show Offset;

import 'package:nativeapi/nativeapi.dart' as native;

import 'surface_geometry.dart';
import 'window_shape.dart';

/// Restricts window pointer input to the current notch outline.
class WindowInputRegion {
  WindowInputRegion(
    this._window, {
    required this.geometry,
    required double progress,
  }) : _progress = progress {
    if (Platform.isLinux) {
      // Linux can restrict pointer input to the notch without clipping drawing.
      _shape = WindowShapeController(_window, geometry, progress: progress);
    } else {
      // Windows setShape clips rendering as well as input, which would clip the
      // Flutter-drawn shadow. Filter hover in Flutter and pass mouse events
      // through outside the notch instead.
      _setMousePassThrough(true);
    }
  }

  final native.Window _window;
  final SurfaceGeometry geometry;
  double _progress;
  WindowShapeController? _shape;
  bool _mousePassThrough = false;

  bool contains(Offset position) {
    return geometry.shapeContains(position, _progress);
  }

  void updateProgress(double progress) {
    _progress = progress;
    _shape?.update(progress);
  }

  void updateGeometry() {
    _shape?.updateGeometry();
  }

  void updatePointer(Offset? position) {
    if (!Platform.isWindows) return;
    if (!geometry.isMeasured) {
      _setMousePassThrough(true);
      return;
    }
    _setMousePassThrough(position == null ? false : !contains(position));
  }

  void _setMousePassThrough(bool passThrough) {
    if (_mousePassThrough == passThrough) return;
    if (!_window.setIgnoreMouseEvents(passThrough, passThrough)) {
      throw StateError('Failed to update mouse pass-through.');
    }
    _mousePassThrough = passThrough;
  }
}
