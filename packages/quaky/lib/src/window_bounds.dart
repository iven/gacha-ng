import 'dart:ui';

const Size _defaultExpandedWindowSize = Size(360, 480);
const Size _defaultCollapsedWindowSize = Size(360, 1);

class WindowGeometry {
  const WindowGeometry({required this.expanded, required this.collapsed});

  final Rect expanded;
  final Rect collapsed;
}

Rect topCenterBounds({required Size windowSize, required Rect displayBounds}) {
  // Align to the physical top edge (not work area) for a top-anchored panel.
  return Rect.fromLTWH(
    displayBounds.left + (displayBounds.width - windowSize.width) / 2,
    displayBounds.top,
    windowSize.width,
    windowSize.height,
  );
}

WindowGeometry resolveWindowGeometry({required Rect displayBounds}) {
  return WindowGeometry(
    expanded: topCenterBounds(
      windowSize: _defaultExpandedWindowSize,
      displayBounds: displayBounds,
    ),
    collapsed: topCenterBounds(
      windowSize: _defaultCollapsedWindowSize,
      displayBounds: displayBounds,
    ),
  );
}
