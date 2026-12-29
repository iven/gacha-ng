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
  bool _canExpand = false;
  bool _pointerInside = false;
  Timer? _dwellTimer;

  void enable({bool? pointerInside}) {
    if (pointerInside != null) {
      _pointerInside = pointerInside;
    }
    _enabled = true;
    _canExpand = !_pointerInside;
  }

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
      _canExpand = true;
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
