import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:window_manager/window_manager.dart';

import 'event_hover_trigger.dart';
import 'forwarded_hover_trigger.dart';
import 'hover_trigger.dart';

class WindowInputPolicy {
  WindowInputPolicy({required VoidCallback onHover})
    : _isWindows = Platform.isWindows,
      hoverTrigger = Platform.isWindows
          ? ForwardedHoverTrigger(onHover: onHover)
          : EventHoverTrigger(onHover: onHover);

  final bool _isWindows;
  final HoverTrigger hoverTrigger;

  void beforeCollapsed(Window window) {
    if (_isWindows) {
      // nativeapi checks the previous extended style when enabling passthrough;
      // becoming layered first makes that value non-zero on a fresh window.
      window.opacity = 0;
      if (!window.setIgnoreMouseEvents(true, true)) {
        window.opacity = 1;
        throw StateError('Failed to enable mouse passthrough.');
      }
    } else {
      window.isNonActivating = true;
    }
  }

  void beforeExpanded(Window window) {
    if (_isWindows) {
      if (window.isIgnoreMouseEvents &&
          !window.setIgnoreMouseEvents(false, false)) {
        throw StateError('Failed to restore mouse interaction.');
      }
    } else {
      window.isNonActivating = false;
    }
  }

  void showCollapsedInitially(Window window) {
    if (_isWindows) {
      window.showInactive();
    } else {
      window.showInactive();
      window.opacity = 0;
    }
  }
}
