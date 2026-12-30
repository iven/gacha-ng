import 'dart:ui';

const Size expandedWindowSize = Size(480, 360);
const Size collapsedWindowSize = Size(480, 1);

Rect topCenterBounds({required Size windowSize, required Rect displayBounds}) {
  // Align to the physical top edge (not work area) for a top-anchored panel.
  return Rect.fromLTWH(
    displayBounds.left + (displayBounds.width - windowSize.width) / 2,
    displayBounds.top,
    windowSize.width,
    windowSize.height,
  );
}
