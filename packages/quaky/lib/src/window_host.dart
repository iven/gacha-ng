import 'dart:io';
import 'dart:ui';

import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'hover_trigger.dart';
import 'window_bounds.dart';

// Non-zero alpha keeps the layered Windows window hit-testable for pointer events.
const double _collapsedOpacity = 1 / 255;

enum _WindowState { collapsed, expanded }

class QuakyWindowHost {
  factory QuakyWindowHost() => _instance;

  QuakyWindowHost._();

  static final QuakyWindowHost _instance = QuakyWindowHost._();

  late final HoverTrigger _hoverTrigger = HoverTrigger(onHover: expand);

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

    if (target == _WindowState.expanded) {
      _expand(window, geometry);
    } else {
      _collapse(window, geometry);
    }
  }

  void _expand(Window window, WindowGeometry geometry) {
    final expandedBounds = geometry.expanded;

    if (!_initialized) {
      _initializeWindow(window);
      window.isNonActivating = false;
      window.opacity = 1;
      _applyBounds(window, expandedBounds);
      if (!window.isVisible) {
        window.show();
      }
      // X11 window managers may ignore keep-above before the window is mapped.
      window.isAlwaysOnTop = true;
    } else {
      _applyBounds(window, expandedBounds);
      window.isNonActivating = false;
      window.opacity = 1;
      if (!window.isVisible) {
        window.show();
      } else {
        window.focus();
      }
      window.isAlwaysOnTop = true;
    }

    _hoverTrigger.disable();
    _state = _WindowState.expanded;
    _initialized = true;
  }

  void _collapse(Window window, WindowGeometry geometry) {
    final collapsedBounds = geometry.collapsed;

    if (!_initialized) {
      _initializeWindow(window);
      window.isNonActivating = true;
      _applyBounds(window, collapsedBounds);
      window.showInactive();
      window.opacity = _collapsedOpacity;
      window.isAlwaysOnTop = true;
    } else {
      if (window.isFocused) {
        window.blur();
      }
      window.isNonActivating = true;
      window.opacity = _collapsedOpacity;
      _applyBounds(window, collapsedBounds);
      window.isAlwaysOnTop = true;
    }

    _hoverTrigger.enable(
      pointerInside: _pointerInsideCollapsed(collapsedBounds),
    );
    _state = _WindowState.collapsed;
    _initialized = true;
  }

  bool? _pointerInsideCollapsed(Rect collapsedBounds) {
    if (!Platform.isWindows) return null;
    // The Windows embedder reports a stationary pointer already over a newly
    // mapped window as PointerAddedEvent; seed presence from the real cursor.
    return collapsedBounds.contains(
      DisplayManager.instance.getCursorPosition().toOffset(),
    );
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
