import 'dart:ui';

import 'package:flutter/widgets.dart';

import 'notch_shape.dart';
import 'window_bounds.dart';

/// Lays out [child] at the expanded window size and animates it with the
/// window transition.
class QuakySurface extends StatelessWidget {
  const QuakySurface({
    super.key,
    required this.animation,
    required this.backgroundColor,
    required this.child,
  });

  final Animation<double> animation;
  final Color backgroundColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: Padding(padding: notchContentPadding, child: child),
      builder: (context, child) {
        final progress = animation.value;
        final visible = progress.clamp(0.0, 1.0);
        final blur = 10 * (1 - visible);
        final content = ImageFiltered(
          enabled: blur > 0,
          imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: child!,
        );
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: expandedWindowSize.width,
            height: notchHeightForProgress(progress),
            child: ClipPath(
              clipper: const NotchClipper(),
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: expandedWindowSize.width,
                maxWidth: expandedWindowSize.width,
                minHeight: expandedWindowSize.height,
                maxHeight: expandedWindowSize.height,
                child: Transform.scale(
                  // Match the surface height so the content fills it.
                  scaleY: progress > 1 ? progress : 0.6 + 0.4 * visible,
                  alignment: Alignment.topCenter,
                  child: ColoredBox(
                    color: visible == 0
                        ? const Color(0x00000000)
                        : backgroundColor,
                    child: Opacity(opacity: visible, child: content),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
