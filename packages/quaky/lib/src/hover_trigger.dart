import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import 'host_ticker_provider.dart';

const Duration _dwellDuration = Duration(milliseconds: 250);

enum _HoverMode { hover, leave }

class HoverTrigger {
  HoverTrigger({
    required this.onHover,
    required this.onLeave,
    this.onHoveringChanged,
    this.isInside,
    this.onPointer,
    this.autoCollapseDelay = const Duration(seconds: 1),
  }) {
    WidgetsFlutterBinding.ensureInitialized();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
  }

  final VoidCallback onHover;
  final VoidCallback onLeave;
  final ValueChanged<bool>? onHoveringChanged;
  final bool Function(Offset position)? isInside;

  /// Receives each pointer position, or null when the pointer is removed.
  /// Returns false when the event was consumed and must not be handled
  /// further; only a removal is ever consumed, such as the removal generated
  /// right after a forwarded movement on a mouse-transparent window.
  final bool Function(Offset? position)? onPointer;

  /// Delay between the pointer leaving and the auto-collapse callback firing.
  Duration autoCollapseDelay;

  /// Remaining fraction of the auto-collapse countdown, from 1 to 0. Stays at
  /// 1 while no countdown is running.
  late final Animation<double> autoCollapseRemaining = ReverseAnimation(
    _countdown,
  );

  _HoverMode? _mode;
  Timer? _timer;
  bool _hovering = false;
  bool _autoCollapseEnabled = true;

  late final AnimationController _countdown = AnimationController(
    vsync: const HostTickerProvider(),
  )..addStatusListener(_handleCountdownStatus);

  /// Whether leaving the window starts the auto-collapse countdown. Turning
  /// this off cancels a running countdown.
  bool get autoCollapseEnabled => _autoCollapseEnabled;

  set autoCollapseEnabled(bool value) {
    if (_autoCollapseEnabled == value) return;
    _autoCollapseEnabled = value;
    if (!value) {
      _cancelCountdown();
    }
  }

  void watchHover() {
    _mode = _HoverMode.hover;
    _cancelCountdown();
  }

  void watchLeave() {
    _mode = _HoverMode.leave;
    _cancelCountdown();
  }

  void disable() {
    _mode = null;
    _cancelCountdown();
    _setHovering(false);
  }

  /// Whether the pointer is currently inside the trigger area.
  bool get isHovering => _hovering;

  /// Restarts the auto-collapse countdown for an expanded notch whose pointer
  /// is already outside.
  void scheduleLeave() {
    if (_mode != _HoverMode.leave) return;
    _cancelCountdown();
    _scheduleCollapse();
  }

  void _handlePointerEvent(PointerEvent event) {
    final mode = _mode;
    if (mode == null) return;

    if (event is PointerAddedEvent || event is PointerHoverEvent) {
      final inside = isInside?.call(event.localPosition) ?? true;
      onPointer?.call(event.localPosition);
      if (inside) {
        _setHovering(true);
        if (mode == _HoverMode.hover) {
          _timer ??= Timer(_dwellDuration, _handleHoverElapsed);
        } else {
          _cancelCountdown();
        }
      } else {
        _handleLeave();
      }
    } else if (event is PointerRemovedEvent) {
      if (onPointer?.call(null) == false) return;
      _handleLeave();
    }
  }

  void _handleLeave() {
    _setHovering(false);
    _scheduleCollapse();
  }

  void _scheduleCollapse() {
    if (_mode != _HoverMode.leave) {
      _cancelTimer();
      return;
    }
    if (!_autoCollapseEnabled) return;
    if (_timer != null || _countdown.isAnimating) return;
    if (autoCollapseDelay == Duration.zero) {
      _timer = Timer(Duration.zero, _finishCollapse);
    } else {
      _countdown.duration = autoCollapseDelay;
      _countdown.forward(from: 0);
    }
  }

  void _handleHoverElapsed() {
    _timer = null;
    onHover();
  }

  void _handleCountdownStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _finishCollapse();
    }
  }

  void _finishCollapse() {
    _timer = null;
    onLeave();
  }

  void _cancelCountdown() {
    _cancelTimer();
    if (_countdown.value == 0 && !_countdown.isAnimating) return;
    _countdown.stop();
    _countdown.reset();
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _setHovering(bool hovering) {
    if (_hovering == hovering) return;
    _hovering = hovering;
    onHoveringChanged?.call(hovering);
  }
}
