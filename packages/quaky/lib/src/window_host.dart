import 'dart:io';
import 'dart:ui';

import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'window_bounds.dart';

enum _WindowState { collapsed, expanded }

class QuakyWindowHost {
  factory QuakyWindowHost() => _instance;

  QuakyWindowHost._();

  static final QuakyWindowHost _instance = QuakyWindowHost._();

  _WindowState _state = _WindowState.collapsed;
  bool _initialized = false;

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  void expand() => _switchTo(_WindowState.expanded);

  void collapse() => _switchTo(_WindowState.collapsed);

  void _switchTo(_WindowState target) {
    if (!isSupported) {
      throw UnsupportedError(
        'QuakyWindowHost is supported only on Linux and Windows.',
      );
    }

    final window = WindowManager.instance.getCurrent();
    if (window == null) {
      throw StateError('No current window found.');
    }

    final display = DisplayManager.instance.getPrimary();
    if (display == null) {
      throw StateError('No primary display found.');
    }

    final position = display.position.toOffset();
    final displaySize = display.size.toSize();
    final displayBounds = Rect.fromLTWH(
      position.dx,
      position.dy,
      displaySize.width,
      displaySize.height,
    );
    final geometry = resolveWindowGeometry(displayBounds: displayBounds);

    if (_initialized && _state == target) {
      return;
    }

    if (!_initialized) {
      _initializeWindow(window);
    }

    final bounds = target == _WindowState.expanded
        ? geometry.expanded
        : geometry.collapsed;
    if (bounds == null) {
      window.hide();
    } else {
      _applyBounds(window, bounds);
      if (!window.isVisible) {
        window.show();
      }
      // X11 window managers may ignore keep-above before the window is mapped.
      window.isAlwaysOnTop = true;
    }

    _state = target;
    _initialized = true;
  }

  void _initializeWindow(Window window) {
    // The Windows runner creates a WS_POPUP window without WS_CAPTION.
    // nativeapi's setFrameless(true) adds WS_CAPTION back on Windows, which
    // imposes a minimum tracking height (56 physical pixels at 144 DPI) and
    // clamps the window above its requested size. Linux still needs
    // setFrameless to remove window decorations.
    if (Platform.isLinux && !window.setFrameless(true)) {
      throw StateError('Failed to set frameless window.');
    }
    window.hasShadow = false;
    window.isVisibleInTaskbar = false;
  }

  void _applyBounds(Window window, Rect bounds) {
    // Fixed size constraints must be set before bounds and before the window is
    // shown; GTK also needs the size hints before the window is mapped.
    final targetSize = Size(bounds.width, bounds.height).toNative();
    final minimumSize = window.minimumSize;
    final grows =
        bounds.width >= minimumSize.width &&
        bounds.height >= minimumSize.height;
    if (grows) {
      window.maximumSize = targetSize;
      window.minimumSize = targetSize;
    } else {
      window.minimumSize = targetSize;
      window.maximumSize = targetSize;
    }
    window.bounds = bounds.toNative();
  }
}
