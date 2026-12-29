import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

const Duration _dwellDuration = Duration(milliseconds: 250);
const Duration _autoCollapseDelay = Duration(milliseconds: 500);

enum _HoverMode { hover, leave }

class HoverTrigger {
  HoverTrigger({required this.onHover, required this.onLeave}) {
    WidgetsFlutterBinding.ensureInitialized();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
  }

  final VoidCallback onHover;
  final VoidCallback onLeave;

  _HoverMode? _mode;
  Timer? _timer;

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
  }

  void _handlePointerEvent(PointerEvent event) {
    final mode = _mode;
    if (mode == null) return;

    if (event is PointerAddedEvent || event is PointerHoverEvent) {
      if (mode == _HoverMode.hover) {
        _timer ??= Timer(_dwellDuration, _handleHoverElapsed);
      } else {
        _cancelTimer();
      }
    } else if (event is PointerRemovedEvent) {
      if (mode == _HoverMode.leave) {
        _timer ??= Timer(_autoCollapseDelay, _handleLeaveElapsed);
      } else {
        _cancelTimer();
      }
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
}
