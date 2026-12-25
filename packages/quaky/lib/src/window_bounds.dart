import 'dart:ui';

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
