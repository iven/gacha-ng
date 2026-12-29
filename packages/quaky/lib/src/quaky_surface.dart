import 'dart:ui';

import 'package:flutter/widgets.dart';

import 'window_bounds.dart';
import 'window_host.dart';

/// Lays out [child] at the expanded window size and animates it with the
/// window transition.
class QuakySurface extends StatelessWidget {
  const QuakySurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!QuakyWindowHost.isSupported) {
      return child;
    }

    final animation = QuakyWindowHost().animation;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final progress = animation.value;
        final visible = progress.clamp(0.0, 1.0);
        final blur = 10 * (1 - visible);
        Widget content = child!;
        if (blur > 0) {
          content = ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: content,
          );
        }
        return ClipRect(
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minWidth: expandedWindowSize.width,
            maxWidth: expandedWindowSize.width,
            minHeight: expandedWindowSize.height,
            maxHeight: expandedWindowSize.height,
            child: Transform.scale(
              // Match the window's overshoot so the surface fills it.
              scaleY: progress > 1 ? progress : 0.6 + 0.4 * visible,
              alignment: Alignment.topCenter,
              child: Opacity(
                // Keep the collapsed 1px line fully opaque; the host fades the
                // whole window to 1/255.
                opacity: visible == 0 ? 1 : visible,
                child: content,
              ),
            ),
          ),
        );
      },
    );
  }
}
