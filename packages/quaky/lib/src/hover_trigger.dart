import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;

const Duration _dwellDuration = Duration(milliseconds: 250);
const Duration _leaveCheckInterval = Duration(milliseconds: 50);

Offset _nativeCursorPosition() {
  final point = DisplayManager.instance.getCursorPosition();
  return Offset(point.x, point.y);
}

abstract class HoverTrigger {
  void enable(Rect triggerBounds);

  void disable();
}

class EventHoverTrigger implements HoverTrigger {
  EventHoverTrigger({required this.onHover}) {
    WidgetsFlutterBinding.ensureInitialized();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
  }

  final VoidCallback onHover;

  bool _enabled = false;
  bool _canExpand = false;
  bool _pointerInside = false;
  Timer? _dwellTimer;

  @override
  void enable(Rect triggerBounds) {
    _cancelDwell();
    _enabled = true;
    _canExpand = !_pointerInside;
  }

  @override
  void disable() {
    _enabled = false;
    _canExpand = false;
    _cancelDwell();
  }

  void _handlePointerEvent(PointerEvent event) {
    if (event is PointerAddedEvent || event is PointerHoverEvent) {
      _pointerInside = true;
      if (_enabled && _canExpand) {
        _startDwell();
      }
    } else if (event is PointerRemovedEvent) {
      _pointerInside = false;
      if (!_enabled) return;
      _cancelDwell();
      if (!_canExpand) {
        _canExpand = true;
      }
    }
  }

  void _startDwell() {
    _dwellTimer ??= Timer(_dwellDuration, _handleDwellElapsed);
  }

  void _handleDwellElapsed() {
    _dwellTimer = null;
    if (_pointerInside) {
      onHover();
    }
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
  }
}

class ForwardedHoverTrigger implements HoverTrigger {
  ForwardedHoverTrigger({
    required this.onHover,
    Offset Function()? cursorPosition,
  }) : _cursorPosition = cursorPosition ?? _nativeCursorPosition {
    WidgetsFlutterBinding.ensureInitialized();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
  }

  final VoidCallback onHover;
  final Offset Function() _cursorPosition;

  Rect? _triggerBounds;
  bool _enabled = false;
  bool _canExpand = false;
  Timer? _dwellTimer;
  Timer? _leaveTimer;

  @override
  void enable(Rect triggerBounds) {
    _triggerBounds = triggerBounds;
    _enabled = true;
    _cancelDwell();
    _stopLeaveCheck();
    if (_isCursorInside(triggerBounds)) {
      _canExpand = false;
      _startLeaveCheck();
    } else {
      _canExpand = true;
    }
  }

  @override
  void disable() {
    _enabled = false;
    _triggerBounds = null;
    _canExpand = false;
    _cancelDwell();
    _stopLeaveCheck();
  }

  void _handlePointerEvent(PointerEvent event) {
    if (!_enabled) return;
    final bounds = _triggerBounds;
    if (bounds == null) return;

    if (event is PointerHoverEvent) {
      if (_canExpand && _isCursorInside(bounds)) {
        _startDwell();
      }
    } else if (event is PointerRemovedEvent) {
      if (_isCursorInside(bounds)) return;
      _cancelDwell();
      if (!_canExpand) {
        _stopLeaveCheck();
        _canExpand = true;
      }
    }
  }

  bool _isCursorInside(Rect bounds) => bounds.contains(_cursorPosition());

  void _startDwell() {
    _dwellTimer ??= Timer(_dwellDuration, _handleDwellElapsed);
  }

  void _handleDwellElapsed() {
    _dwellTimer = null;
    final bounds = _triggerBounds;
    if (bounds != null && _isCursorInside(bounds)) {
      onHover();
    }
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
  }

  void _startLeaveCheck() {
    _leaveTimer ??= Timer.periodic(_leaveCheckInterval, (_) {
      final bounds = _triggerBounds;
      if (!_enabled || bounds == null) {
        _stopLeaveCheck();
        return;
      }
      if (!_isCursorInside(bounds)) {
        _stopLeaveCheck();
        _canExpand = true;
      }
    });
  }

  void _stopLeaveCheck() {
    _leaveTimer?.cancel();
    _leaveTimer = null;
  }
}
