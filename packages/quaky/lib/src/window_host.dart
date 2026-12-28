import 'dart:io';
import 'dart:ui';

import 'package:nativeapi/nativeapi.dart' show DisplayManager;
import 'package:window_manager/window_manager.dart';

import 'window_bounds.dart';

class QuakyWindowHost {
  QuakyWindowHost({required this.size}) {
    if (!size.width.isFinite ||
        size.width <= 0 ||
        !size.height.isFinite ||
        size.height <= 0) {
      throw ArgumentError.value(
        size,
        'size',
        'must have finite positive dimensions',
      );
    }
  }

  final Size size;

  static bool get isSupported => Platform.isLinux || Platform.isWindows;

  void show() {
    if (!isSupported) {
      throw UnsupportedError(
        'QuakyWindowHost is supported only on Linux and Windows.',
      );
    }

    final window = WindowManager.instance.getCurrent();
    if (window == null) {
      throw StateError('No current window found.');
    }

    final display = DisplayManager.instance.getPrimary();
    if (display == null) {
      throw StateError('No primary display found.');
    }

    final position = display.position.toOffset();
    final displaySize = display.size.toSize();
    final rawDisplayBounds = Rect.fromLTWH(
      position.dx,
      position.dy,
      displaySize.width,
      displaySize.height,
    );
    // On Windows nativeapi reports display bounds in physical pixels, while
    // window bounds are set in logical pixels. On Linux, GDK reports display
    // geometry in logical pixels already.
    final displayBounds = Platform.isWindows
        ? physicalBoundsToLogical(
            physicalBounds: rawDisplayBounds,
            scaleFactor: display.scaleFactor,
          )
        : rawDisplayBounds;
    final bounds = topCenterBounds(
      windowSize: size,
      displayBounds: displayBounds,
    );

    window.hide();
    // Fixed size constraints must be set before bounds and before the window is
    // shown; GTK also needs the size hints before the window is mapped.
    window.minimumSize = size.toNative();
    window.maximumSize = size.toNative();
    // The Windows runner creates a WS_POPUP window without WS_CAPTION.
    // nativeapi's setFrameless(true) adds WS_CAPTION back on Windows, which
    // imposes a minimum tracking height (56 physical pixels at 144 DPI) and
    // clamps the window above its requested size. Linux still needs
    // setFrameless to remove window decorations.
    if (Platform.isLinux && !window.setFrameless(true)) {
      throw StateError('Failed to set frameless window.');
    }
    window.hasShadow = false;
    window.isVisibleInTaskbar = false;
    window.bounds = bounds.toNative();
    window.show();
    // X11 window managers may ignore keep-above before the window is mapped.
    window.isAlwaysOnTop = true;
  }
}
