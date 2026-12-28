import 'dart:ui';

/// Converts display bounds from physical pixels to logical pixels.
Rect physicalBoundsToLogical({
  required Rect physicalBounds,
  required double scaleFactor,
}) {
  if (!scaleFactor.isFinite || scaleFactor <= 0) {
    throw ArgumentError.value(
      scaleFactor,
      'scaleFactor',
      'must be finite and positive',
    );
  }

  return Rect.fromLTWH(
    physicalBounds.left / scaleFactor,
    physicalBounds.top / scaleFactor,
    physicalBounds.width / scaleFactor,
    physicalBounds.height / scaleFactor,
  );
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
