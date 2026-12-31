import 'dart:ui';

/// Size of the transparent top-centered panel: half the display width and
/// height, matching DynamicNotchKit.
Size panelSizeFor(Size displaySize) =>
    Size(displaySize.width / 2, displaySize.height / 2);

Rect topCenterBounds({required Size windowSize, required Rect displayBounds}) {
  // Align to the physical top edge (not work area) for a top-anchored panel.
  return Rect.fromLTWH(
    displayBounds.left + (displayBounds.width - windowSize.width) / 2,
    displayBounds.top,
    windowSize.width,
    windowSize.height,
  );
}
