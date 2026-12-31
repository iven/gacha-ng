import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show Listenable, ValueListenable;
import 'package:flutter/widgets.dart';

import 'notch_shape.dart';
import 'window_bounds.dart';
import 'window_shadow.dart';

/// Lays out [child] at the expanded window size and animates it with the
/// window transition.
class QuakySurface extends StatelessWidget {
  const QuakySurface({
    super.key,
    required this.animation,
    required this.shadowStyle,
    required this.backgroundColor,
    required this.child,
  });

  final Animation<double> animation;
  final ValueListenable<NotchShadowStyle> shadowStyle;
  final Color backgroundColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, shadowStyle]),
      child: Padding(padding: notchContentPadding, child: child),
      builder: (context, child) {
        final progress = animation.value;
        final visible = progress.clamp(0.0, 1.0);
        final height = notchHeightForProgress(progress);
        final blur = 10 * (1 - visible);
        final content = ImageFiltered(
          enabled: blur > 0,
          imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: child!,
        );
        final surface = ClipPath(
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
                color: visible == 0 ? const Color(0x00000000) : backgroundColor,
                child: Opacity(opacity: visible, child: content),
              ),
            ),
          ),
        );
        final shadow = shadowStyle.value;
        return Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: expandedWindowSize.width,
            height: height,
            child: Stack(
              alignment: Alignment.topLeft,
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                if (visible == 0)
                  // The engine drops frames whose content is fully transparent,
                  // leaving the Linux embedder without a frame of window size
                  // to draw when the window is first shown.
                  const Positioned(
                    left: 0,
                    top: 0,
                    width: 1,
                    height: 1,
                    child: ColoredBox(color: Color(0x01000000)),
                  ),
                if (shadow.opacity <= 0)
                  surface
                else ...[
                  CustomPaint(
                    painter: _NotchShadowPainter(
                      opacity: shadow.opacity,
                      blurRadius: shadow.blurRadius,
                    ),
                  ),
                  surface,
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NotchShadowPainter extends CustomPainter {
  const _NotchShadowPainter({required this.opacity, required this.blurRadius});

  final double opacity;
  final double blurRadius;

  @override
  void paint(Canvas canvas, Size size) {
    // Approximate three box-blur passes of radius ceil(blur / 3) with one
    // Gaussian.
    final radius = (blurRadius / 3).ceil();
    final sigma = math.sqrt(radius * (radius + 1));
    canvas.drawPath(
      notchPath(size),
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, opacity)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma),
    );
  }

  @override
  bool shouldRepaint(covariant _NotchShadowPainter oldDelegate) {
    return oldDelegate.opacity != opacity ||
        oldDelegate.blurRadius != blurRadius;
  }
}
