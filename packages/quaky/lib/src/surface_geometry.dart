import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'notch_shape.dart';
import 'window_shadow.dart';
import 'window_transition.dart';

/// Height of the collapsed card.
const double collapsedHeight = 1;

/// Panel and card sizes derived from the measured content size.
///
/// [QuakySurface] writes the measured content size during layout; the window
/// host keeps [panelSize] in sync with the display. Listeners are notified
/// when the panel size changes or after a layout that changed the content
/// size.
class SurfaceGeometry extends ChangeNotifier {
  SurfaceGeometry({required this._panelSize, this._contentSize});

  Size _panelSize;
  Size? _contentSize;
  bool _contentChanged = false;

  Size get panelSize => _panelSize;

  /// Measured content size, or null before the content is first laid out.
  Size? get contentSize => _contentSize;

  bool get isMeasured => _contentSize != null;

  /// Expanded card size, or [Size.zero] before the content is measured.
  Size get expandedShapeSize {
    final content = _contentSize;
    if (content == null) return Size.zero;
    return Size(
      content.width + notchContentPadding.horizontal,
      content.height + notchContentPadding.vertical,
    );
  }

  /// Card size at [progress] (0 collapsed, 1 expanded, may overshoot 1 while
  /// the expand animation runs), or [Size.zero] before the content is
  /// measured.
  Size shapeSizeAt(double progress) {
    if (_contentSize == null) return Size.zero;
    final expanded = expandedShapeSize;
    return Size(
      expanded.width,
      collapsedHeight + (expanded.height - collapsedHeight) * progress,
    );
  }

  /// Left offset of the horizontally centered card inside the panel, or 0
  /// before the content is measured.
  double get horizontalOffset {
    if (_contentSize == null) return 0;
    return (_panelSize.width - expandedShapeSize.width) / 2;
  }

  /// Largest content size that keeps the card, its shadow and the expand
  /// overshoot inside the panel horizontally and below.
  Size get maxContentSize {
    final width = math.max(
      0.0,
      _panelSize.width - notchContentPadding.horizontal - 2 * shadowReach,
    );
    final height = math.max(
      0.0,
      collapsedHeight +
          (_panelSize.height - shadowReach - collapsedHeight) / expandPeak -
          notchContentPadding.vertical,
    );
    return Size(width, height);
  }

  /// Whether [panelPosition] (relative to the panel's top-left) is inside the
  /// card shape at [progress].
  bool shapeContains(Offset panelPosition, double progress) {
    if (_contentSize == null) return false;
    return notchPath(shapeSizeAt(progress))
        .contains(panelPosition - Offset(horizontalOffset, 0));
  }

  /// Updates the panel size and notifies listeners.
  void updatePanelSize(Size panelSize) {
    if (panelSize == _panelSize) return;
    _panelSize = panelSize;
    notifyListeners();
  }

  /// Records the measured content size without notifying listeners, so the
  /// same frame paints with the new size. Returns whether the size changed.
  bool writeContentSize(Size contentSize) {
    if (contentSize == _contentSize) return false;
    _contentSize = contentSize;
    _contentChanged = true;
    return true;
  }

  /// Notifies listeners if [writeContentSize] changed the content size since
  /// the last call. Called after the frame completes.
  void flushContentSizeChange() {
    if (!_contentChanged) return;
    _contentChanged = false;
    notifyListeners();
  }
}
