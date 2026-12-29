import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'hover_trigger.dart';
import 'window_bounds.dart';

// Non-zero alpha keeps the layered Windows window hit-testable for pointer events.
const double _collapsedOpacity = 1 / 255;
const Duration _transitionDuration = Duration(milliseconds: 400);
const Curve _expandCurve = Cubic(0.175, 0.885, 0.32, 1.15);
const Curve _collapseCurve = Curves.easeOutCubic;

enum _WindowState { collapsed, expanded }

class _HostTickerProvider implements TickerProvider {
  const _HostTickerProvider();

  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class QuakyWindowHost {
  factory QuakyWindowHost() => _instance;

  QuakyWindowHost._() {
    _controller = AnimationController(
      vsync: const _HostTickerProvider(),
      duration: _transitionDuration,
    )..addStatusListener(_handleAnimationStatus);
    _animation = CurvedAnimation(
      parent: _controller,
      curve: _expandCurve,
      reverseCurve: _collapseCurve.flipped,
    )..addListener(_applyAnimatedBounds);
  }

  static final QuakyWindowHost _instance = QuakyWindowHost._();

  late final AnimationController _controller;
  late final CurvedAnimation _animation;
  late Window _window;
  late WindowGeometry _geometry;

  late final HoverTrigger _hoverTrigger = HoverTrigger(
    onHover: expand,
    onLeave: collapse,
  );

  _WindowState _state = _WindowState.collapsed;
  bool _initialized = false;

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  Animation<double> get animation => _animation;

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

    _window = window;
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
    _controller.forward();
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
      _controller.reverse();
    }
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchHover();
    _state = _WindowState.collapsed;
    _initialized = true;
  }

  void _applyAnimatedBounds() {
    final bounds = Rect.lerp(
      _geometry.collapsed,
      _geometry.expanded,
      _animation.value,
    )!;
    _applyBounds(bounds);
  }

  void _handleAnimationStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _window.focus();
    } else if (status == AnimationStatus.dismissed) {
      _window.opacity = _collapsedOpacity;
    }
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
