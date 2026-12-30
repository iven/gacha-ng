import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

const Duration _dwellDuration = Duration(milliseconds: 250);
const Duration _autoCollapseDelay = Duration(milliseconds: 500);

enum _HoverMode { hover, leave }

class HoverTrigger {
  HoverTrigger({
    required this.onHover,
    required this.onLeave,
    this.onHoveringChanged,
    this.isInside,
    this.onInsideChanged,
    this.onPointerRemoved,
  }) {
    WidgetsFlutterBinding.ensureInitialized();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
  }

  final VoidCallback onHover;
  final VoidCallback onLeave;
  final ValueChanged<bool>? onHoveringChanged;
  final bool Function(Offset position)? isInside;
  final ValueChanged<bool>? onInsideChanged;
  final VoidCallback? onPointerRemoved;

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

  void _handlePointerEvent(PointerEvent event) {
    final mode = _mode;
    if (mode == null) return;

    if (event is PointerAddedEvent || event is PointerHoverEvent) {
      final inside = isInside?.call(event.localPosition) ?? true;
      onInsideChanged?.call(inside);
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
      onPointerRemoved?.call();
      _handleLeave();
    }
  }

  void _handleLeave() {
    _setHovering(false);
    if (_mode == _HoverMode.leave) {
      _timer ??= Timer(_autoCollapseDelay, _handleLeaveElapsed);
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
