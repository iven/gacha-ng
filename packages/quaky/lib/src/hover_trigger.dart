import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

const Duration _dwellDuration = Duration(milliseconds: 250);

class HoverTrigger {
  HoverTrigger({required this.onHover}) {
    WidgetsFlutterBinding.ensureInitialized();
    GestureBinding.instance.pointerRouter.addGlobalRoute(_handlePointerEvent);
  }

  final VoidCallback onHover;

  bool _enabled = false;
  Timer? _dwellTimer;

  void enable() {
    _enabled = true;
  }

  void disable() {
    _enabled = false;
    _cancelDwell();
  }

  void _handlePointerEvent(PointerEvent event) {
    if (!_enabled) return;
    if (event is PointerAddedEvent || event is PointerHoverEvent) {
      _startDwell();
    } else if (event is PointerRemovedEvent) {
      _cancelDwell();
    }
  }

  void _startDwell() {
    _dwellTimer ??= Timer(_dwellDuration, _handleDwellElapsed);
  }

  void _handleDwellElapsed() {
    _dwellTimer = null;
    onHover();
  }

  void _cancelDwell() {
    _dwellTimer?.cancel();
    _dwellTimer = null;
  }
}
