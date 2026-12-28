import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:nativeapi/nativeapi.dart' show DisplayManager;

import 'hover_trigger.dart';

const Duration _leaveCheckInterval = Duration(milliseconds: 50);

Offset _nativeCursorPosition() {
  final point = DisplayManager.instance.getCursorPosition();
  return Offset(point.x, point.y);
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
  bool _canExpand = false;
  Timer? _dwellTimer;
  Timer? _leaveTimer;

  @override
  void enable(Rect triggerBounds) {
    _triggerBounds = triggerBounds;
    if (_isCursorInside(triggerBounds)) {
      _canExpand = false;
      _startLeaveCheck();
    } else {
      _canExpand = true;
    }
  }

  @override
  void disable() {
    _triggerBounds = null;
    _canExpand = false;
    _cancelDwell();
    _stopLeaveCheck();
  }

  void _handlePointerEvent(PointerEvent event) {
    final bounds = _triggerBounds;
    if (bounds == null) return;

    if (event is PointerHoverEvent) {
      if (_canExpand && _isCursorInside(bounds)) {
        _startDwell();
      }
    } else if (event is PointerRemovedEvent) {
      if (_isCursorInside(bounds)) return;
      _cancelDwell();
      _stopLeaveCheck();
      _canExpand = true;
    }
  }

  bool _isCursorInside(Rect bounds) => bounds.contains(_cursorPosition());

  void _startDwell() {
    _dwellTimer ??= Timer(hoverDwellDuration, _handleDwellElapsed);
  }

  void _handleDwellElapsed() {
    _dwellTimer = null;
    if (_isCursorInside(_triggerBounds!)) {
      onHover();
    }
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
  }

  void _startLeaveCheck() {
    _leaveTimer ??= Timer.periodic(_leaveCheckInterval, (_) {
      if (!_isCursorInside(_triggerBounds!)) {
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
