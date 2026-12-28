import 'dart:ui';

const Size _defaultExpandedWindowSize = Size(360, 480);
const Size _defaultCollapsedWindowSize = Size(360, 1);

class WindowGeometry {
  const WindowGeometry({required this.expanded, required this.collapsed});

  final Rect expanded;
  final Rect collapsed;
}

Rect topCenterBounds({required Size windowSize, required Rect displayBounds}) {
  if (!displayBounds.width.isFinite ||
      displayBounds.width <= 0 ||
      !displayBounds.height.isFinite ||
      displayBounds.height <= 0) {
    throw ArgumentError.value(
      displayBounds,
      'displayBounds',
      'must have finite positive dimensions',
    );
  }

  // Align to the physical top edge (not work area) for a top-anchored panel.
  return Rect.fromLTWH(
    displayBounds.left + (displayBounds.width - windowSize.width) / 2,
    displayBounds.top,
    windowSize.width,
    windowSize.height,
  );
}

WindowGeometry resolveWindowGeometry({
  required Rect displayBounds,
  Size? notchSize,
}) {
  final expanded = topCenterBounds(
    windowSize: _defaultExpandedWindowSize,
    displayBounds: displayBounds,
  );
  if (notchSize == null) {
    return WindowGeometry(
      expanded: expanded,
      collapsed: topCenterBounds(
        windowSize: _defaultCollapsedWindowSize,
        displayBounds: displayBounds,
      ),
    );
  }
  if (!notchSize.width.isFinite ||
      notchSize.width <= 0 ||
      !notchSize.height.isFinite ||
      notchSize.height <= 0) {
    throw ArgumentError.value(
      notchSize,
      'notchSize',
      'must have finite positive dimensions',
    );
  }
  return WindowGeometry(
    expanded: expanded,
    collapsed: topCenterBounds(
      windowSize: notchSize,
      displayBounds: displayBounds,
    ),
  );
}
