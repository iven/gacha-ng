import 'dart:ui';

const Size expandedWindowSize = Size(360, 480);
const Size collapsedWindowSize = Size(360, 1);

Rect topCenterBounds({required Size windowSize, required Rect displayBounds}) {
  // Align to the physical top edge (not work area) for a top-anchored panel.
  return Rect.fromLTWH(
    displayBounds.left + (displayBounds.width - windowSize.width) / 2,
    displayBounds.top,
    windowSize.width,
    windowSize.height,
  );
}
