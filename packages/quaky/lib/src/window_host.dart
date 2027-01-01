import 'dart:io';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'hover_trigger.dart';
import 'surface_geometry.dart';
import 'window_bounds.dart';
import 'window_event.dart';
import 'window_input_region.dart';
import 'window_lifecycle.dart';
import 'window_shadow.dart';

// Linux maps the window before Flutter paints its first frame, so GTK's black
// surface shows through until the user first interacts with the notch. Windows
// keeps the window hidden until the first frame and relies on layered mouse
// pass-through instead.
const double _initialOpacity = 1 / 255;

enum _WindowState { collapsed, expanded }

class QuakyWindowHost {
  factory QuakyWindowHost() => _instance;

  QuakyWindowHost._() {
    _lifecycle.animation.addListener(_handleAnimationChanged);
    _pinned.addListener(_handlePinnedChanged);
  }

  static final QuakyWindowHost _instance = QuakyWindowHost._();

  late final WindowLifecycle _lifecycle = WindowLifecycle(
    onExpandCompleted: _handleTransitionCompleted,
  );

  late Window _window;
  late SurfaceGeometry _geometry;
  Rect? _fixedBounds;
  WindowInputRegion? _inputRegion;
  WindowShadowController? _windowShadow;
  final ValueNotifier<NotchShadowStyle> _shadowStyle = ValueNotifier((
    opacity: 0,
    blurRadius: 10,
  ));
  final ValueNotifier<bool> _pinned = ValueNotifier(false);
  final ValueNotifier<bool> _keepCollapsed = ValueNotifier(false);

  late final HoverTrigger _hoverTrigger = HoverTrigger(
    onHover: () => _requestExpand(QuakyTransitionReason.pointer),
    onLeave: _handleLeave,
    onHoveringChanged: _handleHoveringChanged,
    isInside: (position) => _inputRegion?.contains(position) ?? true,
    onPointer: (position) => _inputRegion?.updatePointer(position) ?? true,
  );

  bool _initialized = false;
  bool _focusWhenTransitionCompletes = false;

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  Animation<double> get animation => _lifecycle.animation;

  void addListener(QuakyWindowEventListener listener) {
    _lifecycle.addListener(listener);
  }

  void removeListener(QuakyWindowEventListener listener) {
    _lifecycle.removeListener(listener);
  }

  ValueListenable<NotchShadowStyle> get shadowStyle => _shadowStyle;

  ValueListenable<bool> get pinned => _pinned;

  ValueListenable<bool> get keepCollapsed => _keepCollapsed;

  Duration get autoCollapseDelay => _hoverTrigger.autoCollapseDelay;

  Animation<double> get autoCollapseRemaining =>
      _hoverTrigger.autoCollapseRemaining;

  SurfaceGeometry get geometry => _geometry;

  void expand({bool takeFocus = true}) {
    _requestExpand(QuakyTransitionReason.api, takeFocus: takeFocus);
  }

  void _requestExpand(QuakyTransitionReason reason, {bool takeFocus = true}) {
    if (_keepCollapsed.value) return;
    if (_lifecycle.isExpanded) {
      if (!takeFocus) return;
      if (_lifecycle.animation.isCompleted) {
        _window.focus();
      } else {
        _focusWhenTransitionCompletes = true;
      }
      return;
    }
    _focusWhenTransitionCompletes = takeFocus;
    _switchTo(_WindowState.expanded, reason);
  }

  void collapse() {
    _pinned.value = false;
    _collapseWindow(QuakyTransitionReason.api);
  }

  void setKeepCollapsed(bool value) {
    if (_keepCollapsed.value == value) return;
    _keepCollapsed.value = value;
    if (value) {
      _collapseWindow(QuakyTransitionReason.stateChange);
    } else if (_pinned.value || _hoverTrigger.isHovering) {
      _requestExpand(QuakyTransitionReason.stateChange);
    }
  }

  void setAutoCollapseDelay(Duration delay) {
    if (delay.isNegative) {
      throw ArgumentError.value(delay, 'delay', 'must not be negative');
    }
    if (_hoverTrigger.autoCollapseDelay == delay) return;
    _hoverTrigger.autoCollapseDelay = delay;
    if (!_hoverTrigger.isHovering) {
      _hoverTrigger.scheduleLeave();
    }
  }

  void _collapseWindow(QuakyTransitionReason reason) =>
      _switchTo(_WindowState.collapsed, reason);

  void pin() {
    _pinned.value = true;
    _requestExpand(QuakyTransitionReason.stateChange);
  }

  void unpin() {
    _pinned.value = false;
    if (!_hoverTrigger.isHovering) {
      _hoverTrigger.scheduleLeave();
    }
  }

  void togglePin() {
    if (_pinned.value) {
      unpin();
    } else {
      pin();
    }
  }

  void _handleLeave() {
    if (_pinned.value) return;
    _collapseWindow(QuakyTransitionReason.autoCollapse);
  }

  void _handlePinnedChanged() {
    _hoverTrigger.autoCollapseEnabled = !_pinned.value;
  }

  void _handleTransitionCompleted() {
    if (!_focusWhenTransitionCompletes) return;
    _focusWhenTransitionCompletes = false;
    _window.focus();
  }

  void _handleAnimationChanged() {
    final progress = _lifecycle.animation.value;
    _inputRegion?.updateProgress(progress);
    _windowShadow?.updateProgress(progress);
  }

  void _handleGeometryChanged() {
    _inputRegion?.updateGeometry();
  }

  void _handleHoveringChanged(bool hovering) {
    if (hovering && Platform.isLinux) {
      _window.opacity = 1;
    }
    _windowShadow?.setHovering(hovering);
    if (hovering && _lifecycle.isExpanded) {
      expand();
    }
  }

  void _switchTo(_WindowState target, QuakyTransitionReason reason) {
    if (!isSupported) {
      throw UnsupportedError(
        'QuakyWindowHost is supported only on Linux and Windows.',
      );
    }
    if (_initialized &&
        _lifecycle.isExpanded == (target == _WindowState.expanded)) {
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
    final panelSize = panelSizeFor(displaySize);
    final panelBounds = topCenterBounds(
      windowSize: panelSize,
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
      _geometry = SurfaceGeometry(panelSize: panelSize);
      _initializeWindow(panelBounds);
      _geometry.addListener(_handleGeometryChanged);
    } else {
      _geometry.updatePanelSize(panelSize);
      if (panelBounds != _fixedBounds) {
        _fixedBounds = panelBounds;
        _applyBounds(panelBounds);
      }
    }

    if (target == _WindowState.expanded) {
      _expand(reason);
    } else {
      _collapse(reason);
    }
  }

  void _expand(QuakyTransitionReason reason) {
    _window.isNonActivating = false;
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchLeave();
    _initialized = true;
    _lifecycle.expand(reason);
  }

  void _collapse(QuakyTransitionReason reason) {
    _focusWhenTransitionCompletes = false;
    if (_window.isFocused) {
      _window.blur();
    }
    _window.isNonActivating = true;
    _window.isAlwaysOnTop = true;

    _hoverTrigger.watchHover();
    _initialized = true;
    _lifecycle.collapse(reason);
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
    _inputRegion = WindowInputRegion(_window, geometry: _geometry, progress: 0);
    if (Platform.isLinux) {
      _window.opacity = _initialOpacity;
    }
    WidgetsFlutterBinding.ensureInitialized().waitUntilFirstFrameRasterized
        .then((_) {
          _window.showInactive();
          // The position requested while the window was hidden is not applied
          // when it is mapped, so restore the bounds after showing it.
          _applyBounds(_fixedBounds!);
          // X11 window managers may ignore keep-above before the window is mapped.
          _window.isAlwaysOnTop = true;
        });
  }

  void _applyBounds(Rect bounds) {
    _window.bounds = bounds.toNative();
  }
}
