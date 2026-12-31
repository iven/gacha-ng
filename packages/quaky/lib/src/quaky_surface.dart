import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart' show Listenable, ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'notch_shape.dart';
import 'surface_geometry.dart';
import 'window_shadow.dart';

/// Lays out [child] with the content size derived from [geometry] and animates
/// the notch surface with the window transition.
class QuakySurface extends StatelessWidget {
  const QuakySurface({
    super.key,
    required this.animation,
    required this.shadowStyle,
    required this.geometry,
    required this.backgroundColor,
    required this.child,
  });

  final Animation<double> animation;
  final ValueListenable<NotchShadowStyle> shadowStyle;
  final SurfaceGeometry geometry;
  final Color backgroundColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, shadowStyle, geometry]),
      child: Padding(padding: notchContentPadding, child: child),
      builder: (context, child) {
        final progress = animation.value;
        final visible = progress.clamp(0.0, 1.0);
        final blur = 10 * (1 - visible);
        final surface = Transform.scale(
          // Match the surface height so the content fills it.
          scaleY: progress > 1 ? progress : 0.6 + 0.4 * visible,
          alignment: Alignment.topCenter,
          child: ColoredBox(
            color: visible == 0 ? const Color(0x00000000) : backgroundColor,
            child: Opacity(
              opacity: visible,
              child: ImageFiltered(
                enabled: blur > 0,
                imageFilter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: child!,
              ),
            ),
          ),
        );
        return Stack(
          alignment: Alignment.topLeft,
          fit: StackFit.expand,
          children: [
            if (visible == 0)
              // The engine drops frames whose content is fully transparent,
              // leaving the Linux embedder without a frame of window size to
              // draw when the window is first shown.
              const Positioned(
                left: 0,
                top: 0,
                width: 1,
                height: 1,
                child: ColoredBox(color: Color(0x01000000)),
              ),
            Align(
              alignment: Alignment.topCenter,
              child: _QuakySurfaceLayout(
                geometry: geometry,
                panelSize: geometry.panelSize,
                progress: progress,
                shadow: shadowStyle.value,
                child: surface,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _QuakySurfaceLayout extends SingleChildRenderObjectWidget {
  const _QuakySurfaceLayout({
    required this.geometry,
    required this.panelSize,
    required this.progress,
    required this.shadow,
    required super.child,
  });

  final SurfaceGeometry geometry;
  final Size panelSize;
  final double progress;
  final NotchShadowStyle shadow;

  @override
  _RenderQuakySurface createRenderObject(BuildContext context) {
    return _RenderQuakySurface(
      geometry: geometry,
      progress: progress,
      shadow: shadow,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderQuakySurface renderObject,
  ) {
    renderObject
      ..geometry = geometry
      ..panelSize = panelSize
      ..progress = progress
      ..shadow = shadow;
  }
}

class _RenderQuakySurface extends RenderProxyBox {
  _RenderQuakySurface({
    required this._geometry,
    required this._progress,
    required this._shadow,
  });

  SurfaceGeometry _geometry;
  Size _panelSize = Size.zero;
  double _progress;
  NotchShadowStyle _shadow;

  SurfaceGeometry get geometry => _geometry;
  set geometry(SurfaceGeometry value) {
    if (identical(value, _geometry)) return;
    _geometry = value;
    markNeedsLayout();
  }

  Size get panelSize => _panelSize;
  set panelSize(Size value) {
    if (value == _panelSize) return;
    _panelSize = value;
    markNeedsLayout();
  }

  double get progress => _progress;
  set progress(double value) {
    if (value == _progress) return;
    _progress = value;
    markNeedsLayout();
  }

  NotchShadowStyle get shadow => _shadow;
  set shadow(NotchShadowStyle value) {
    if (value == _shadow) return;
    _shadow = value;
    markNeedsPaint();
  }

  @override
  void performLayout() {
    final maxContent = geometry.maxContentSize;
    final padding = notchContentPadding;
    child!.layout(
      BoxConstraints(
        maxWidth: math.max(0, maxContent.width + padding.horizontal),
        maxHeight: math.max(0, maxContent.height + padding.vertical),
      ),
      parentUsesSize: true,
    );
    final childSize = child!.size;
    final contentSize = Size(
      math.max(0, childSize.width - padding.horizontal),
      math.max(0, childSize.height - padding.vertical),
    );
    if (geometry.writeContentSize(contentSize)) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        geometry.flushContentSizeChange();
      });
    }
    size = constraints.constrain(geometry.shapeSizeAt(progress));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final shadow = _shadow;
    if (shadow.opacity > 0) {
      final canvas = context.canvas;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      NotchShadowPainter(
        opacity: shadow.opacity,
        blurRadius: shadow.blurRadius,
      ).paint(canvas, size);
      canvas.restore();
    }
    context.pushClipPath(
      needsCompositing,
      offset,
      Offset.zero & size,
      notchPath(size),
      (context, offset) => context.paintChild(child!, offset),
    );
  }
}
