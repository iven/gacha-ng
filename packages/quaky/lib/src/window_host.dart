import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'hover_trigger.dart';
import 'window_bounds.dart';
import 'window_transition.dart';

// Non-zero alpha keeps the layered Windows window hit-testable for pointer events.
const double _collapsedOpacity = 1 / 255;

enum _WindowState { collapsed, expanded }

class QuakyWindowHost {
  factory QuakyWindowHost() => _instance;

  QuakyWindowHost._();

  static final QuakyWindowHost _instance = QuakyWindowHost._();

  late final WindowTransition _transition = WindowTransition(
    applyBounds: _applyBounds,
    onCompleted: () => _window.focus(),
    onDismissed: () => _window.opacity = _collapsedOpacity,
  );

  late Window _window;
  late WindowGeometry _geometry;

  late final HoverTrigger _hoverTrigger = HoverTrigger(
    onHover: expand,
    onLeave: collapse,
  );

  _WindowState _state = _WindowState.collapsed;
  bool _initialized = false;

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  Animation<double> get animation => _transition.animation;

  void expand() => _switchTo(_WindowState.expanded);

  void collapse() => _switchTo(_WindowState.collapsed);

  void _switchTo(_WindowState target) {
    if (!isSupported) {
      throw UnsupportedError(
        'QuakyWindowHost is supported only on Linux and Windows.',
      );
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
      // The collapsed window is non-activating, which WindowManager.getCurrent
      // ignores, so resolve the handle before the first collapse and reuse it.
      final window = WindowManager.instance.getCurrent();
      if (window == null) {
        throw StateError('No current window found.');
      }
      _window = window;
    }
    _geometry = geometry;

    if (target == _WindowState.expanded) {
      _expand();
    } else {
      _collapse();
    }
  }

  void _expand() {
    final first = !_initialized;
    if (first) {
      _initializeWindow();
    }
    _window.isNonActivating = false;
    _window.opacity = 1;
    if (first) {
      _applyBounds(_geometry.collapsed);
      if (!_window.isVisible) {
        _window.show();
      }
    }
    // X11 window managers may ignore keep-above before the window is mapped.
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchLeave();
    _state = _WindowState.expanded;
    _initialized = true;
    _transition.expand(_geometry);
  }

  void _collapse() {
    final first = !_initialized;
    if (first) {
      _initializeWindow();
    }
    if (_window.isFocused) {
      _window.blur();
    }
    _window.isNonActivating = true;
    if (first) {
      _applyBounds(_geometry.collapsed);
      _window.showInactive();
      _window.opacity = _collapsedOpacity;
    } else {
      _transition.collapse(_geometry);
    }
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchHover();
    _state = _WindowState.collapsed;
    _initialized = true;
  }

  void _initializeWindow() {
    // The Windows runner creates a WS_POPUP window without WS_CAPTION.
    // nativeapi's setFrameless(true) adds WS_CAPTION back on Windows, which
    // imposes a minimum tracking height (56 physical pixels at 144 DPI) and
    // clamps the window above its requested size. Linux still needs
    // setFrameless to remove window decorations.
    if (Platform.isLinux && !_window.setFrameless(true)) {
      throw StateError('Failed to set frameless window.');
    }
    _window.hasShadow = false;
    _window.isVisibleInTaskbar = false;
    _window.backgroundColor = const Color(0x00000000).toNative();
  }

  void _applyBounds(Rect bounds) {
    // Fixed size constraints must be set before bounds and before the window is
    // shown; GTK also needs the size hints before the window is mapped.
    final targetSize = Size(bounds.width, bounds.height).toNative();
    final minimumSize = _window.minimumSize;
    final grows =
        bounds.width >= minimumSize.width &&
        bounds.height >= minimumSize.height;
    if (grows) {
      _window.maximumSize = targetSize;
      _window.minimumSize = targetSize;
    } else {
      _window.minimumSize = targetSize;
      _window.maximumSize = targetSize;
    }
    _window.bounds = bounds.toNative();
  }
}
