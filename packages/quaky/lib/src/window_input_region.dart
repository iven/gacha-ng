import 'dart:io';
import 'dart:ui' show Offset, Size;

import 'package:nativeapi/nativeapi.dart' as native;

import 'notch_shape.dart';
import 'window_bounds.dart';
import 'window_shape.dart';

/// Restricts window pointer input to the current notch outline.
class WindowInputRegion {
  WindowInputRegion(this._window, {required double progress})
    : _progress = progress {
    if (Platform.isLinux) {
      // Linux can restrict pointer input to the notch without clipping drawing.
      _shape = WindowShapeController(_window, progress: progress);
    } else {
      // Windows setShape clips rendering as well as input, which would clip the
      // Flutter-drawn shadow. Filter hover in Flutter and pass mouse events
      // through outside the notch instead.
      _setMousePassThrough(true);
    }
  }

  final native.Window _window;
  double _progress;
  WindowShapeController? _shape;
  bool _mousePassThrough = false;

  bool contains(Offset position) {
    final size = Size(
      expandedWindowSize.width,
      notchHeightForProgress(_progress),
    );
    return notchPath(size).contains(position);
  }

  void updateProgress(double progress) {
    _progress = progress;
    _shape?.update(progress);
  }

  void updatePointer(Offset? position) {
    if (!Platform.isWindows) return;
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
