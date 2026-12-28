import 'dart:ui';

const Duration hoverDwellDuration = Duration(milliseconds: 250);

abstract class HoverTrigger {
  void enable(Rect triggerBounds);

  void disable();
}
