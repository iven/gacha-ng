import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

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

  _HoverMode? _mode;
  Timer? _timer;
  bool _hovering = false;

  void watchHover() {
    _mode = _HoverMode.hover;
    _cancelTimer();
  }

  void watchLeave() {
    _mode = _HoverMode.leave;
    _cancelTimer();
  }

  void disable() {
    _mode = null;
    _cancelTimer();
    _setHovering(false);
  }

  /// Whether the pointer is currently inside the trigger area.
  bool get isHovering => _hovering;

  /// Restarts the auto-collapse countdown for an expanded notch whose pointer
  /// is already outside.
  void scheduleLeave() {
    if (_mode != _HoverMode.leave) return;
    _cancelTimer();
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
          _cancelTimer();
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
    if (_mode == _HoverMode.leave) {
      _timer ??= Timer(autoCollapseDelay, _handleLeaveElapsed);
    } else {
      _cancelTimer();
    }
  }

  void _handleHoverElapsed() {
    _timer = null;
    onHover();
  }

  void _handleLeaveElapsed() {
    _timer = null;
    onLeave();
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
