import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'hover_trigger.dart';
import 'notch_shape.dart';
import 'window_bounds.dart';
import 'window_shape.dart';
import 'window_shadow.dart';
import 'window_transition.dart';

enum _WindowState { collapsed, expanded }

class QuakyWindowHost {
  factory QuakyWindowHost() => _instance;

  QuakyWindowHost._() {
    _transition.animation.addListener(_handleAnimationChanged);
  }

  static final QuakyWindowHost _instance = QuakyWindowHost._();

  late final WindowTransition _transition = WindowTransition(
    onCompleted: () => _window.focus(),
  );

  late Window _window;
  Rect? _fixedBounds;
  WindowShapeController? _windowShape;
  WindowShadowController? _windowShadow;
  final ValueNotifier<NotchShadowStyle> _shadowStyle = ValueNotifier((
    opacity: 0,
    blurRadius: 10,
  ));

  late final HoverTrigger _hoverTrigger = HoverTrigger(
    onHover: expand,
    onLeave: collapse,
    onHoveringChanged: _handleHoveringChanged,
    isInside: _isInsideNotch,
    onInsideChanged: _handleInsideChanged,
    onPointerRemoved: _handlePointerRemoved,
  );

  _WindowState _state = _WindowState.collapsed;
  bool _initialized = false;
  bool _mousePassThrough = false;

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  Animation<double> get animation => _transition.animation;

  ValueListenable<NotchShadowStyle> get shadowStyle => _shadowStyle;

  void expand() => _switchTo(_WindowState.expanded);

  void collapse() => _switchTo(_WindowState.collapsed);

  void _handleAnimationChanged() {
    final progress = _transition.animation.value;
    _windowShape?.update(progress);
    _windowShadow?.updateProgress(progress);
  }

  void _handleHoveringChanged(bool hovering) {
    _windowShadow?.setHovering(hovering);
  }

  bool _isInsideNotch(Offset position) {
    final size = Size(
      expandedWindowSize.width,
      notchHeightForProgress(_transition.animation.value),
    );
    return notchPath(size).contains(position);
  }

  void _handleInsideChanged(bool inside) {
    _setMousePassThrough(!inside);
  }

  void _handlePointerRemoved() {
    _setMousePassThrough(false);
  }

  void _setMousePassThrough(bool passThrough) {
    if (!Platform.isWindows || _mousePassThrough == passThrough) return;
    if (!_window.setIgnoreMouseEvents(passThrough, passThrough)) {
      throw StateError('Failed to update mouse pass-through.');
    }
    _mousePassThrough = passThrough;
  }

  void _switchTo(_WindowState target) {
    if (!isSupported) {
      throw UnsupportedError(
        'QuakyWindowHost is supported only on Linux and Windows.',
      );
    }
    if (_initialized && _state == target) {
      return;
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
    final maxSize = maxTransitionSize(
      expanded: expandedWindowSize,
      collapsed: collapsedWindowSize,
    );
    final fixedBounds = topCenterBounds(
      windowSize: Size(maxSize.width, maxSize.height.ceilToDouble()),
      displayBounds: displayBounds,
    );

    if (!_initialized) {
      // The collapsed window is non-activating, which WindowManager.getCurrent
      // ignores, so resolve the handle before the first collapse and reuse it.
      final window = WindowManager.instance.getCurrent();
      if (window == null) {
        throw StateError('No current window found.');
      }
      _window = window;
      _initializeWindow(fixedBounds);
    } else if (fixedBounds != _fixedBounds) {
      _fixedBounds = fixedBounds;
      _applyBounds(fixedBounds);
    }

    if (target == _WindowState.expanded) {
      _expand();
    } else {
      _collapse();
    }
  }

  void _expand() {
    final first = !_initialized;
    _window.isNonActivating = false;
    if (first && !_window.isVisible) {
      _window.show();
    }
    // X11 window managers may ignore keep-above before the window is mapped.
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchLeave();
    _state = _WindowState.expanded;
    _initialized = true;
    _transition.expand();
  }

  void _collapse() {
    final first = !_initialized;
    if (_window.isFocused) {
      _window.blur();
    }
    _window.isNonActivating = true;
    if (first) {
      _window.showInactive();
    } else {
      _transition.collapse();
    }
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchHover();
    _state = _WindowState.collapsed;
    _initialized = true;
  }

  void _initializeWindow(Rect bounds) {
    _window.titleBarStyle = TitleBarStyle.hidden;
    _window.isResizable = false;
    _window.hasShadow = false;
    _window.isVisibleInTaskbar = false;
    _window.backgroundColor = const Color(0x00000000).toNative();
    _fixedBounds = bounds;
    _applyBounds(bounds);
    _windowShadow = WindowShadowController(progress: 0, style: _shadowStyle);
    if (Platform.isLinux) {
      // Linux can restrict pointer input to the notch without clipping drawing.
      _windowShape = WindowShapeController(_window, progress: 0);
    } else {
      // Windows setShape clips rendering as well as input, which would clip the
      // Flutter-drawn shadow. Filter hover in Flutter and pass mouse events
      // through outside the notch instead.
      _setMousePassThrough(true);
    }
  }

  void _applyBounds(Rect bounds) {
    _window.bounds = bounds.toNative();
  }
}
