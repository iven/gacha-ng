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
      child: child,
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
                child: Padding(
                  padding: notchContentPadding,
                  child: _QuakyContentMeasure(
                    geometry: geometry,
                    panelSize: geometry.panelSize,
                    child: child!,
                  ),
                ),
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
    child!.layout(
      BoxConstraints(
        maxWidth: geometry.panelSize.width,
        maxHeight: geometry.panelSize.height,
      ),
      parentUsesSize: true,
    );
    size = _sizeFor(constraints);
  }

  Size _sizeFor(BoxConstraints constraints) {
    return constraints.constrain(geometry.shapeSizeAt(progress));
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => _sizeFor(constraints);

  @override
  double computeMinIntrinsicWidth(double height) =>
      geometry.shapeSizeAt(progress).width;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      geometry.shapeSizeAt(progress).width;

  @override
  double computeMinIntrinsicHeight(double width) =>
      geometry.shapeSizeAt(progress).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      geometry.shapeSizeAt(progress).height;

  @override
  void paint(PaintingContext context, Offset offset) {
    final shadow = _shadow;
    if (shadow.opacity > 0) {
      final canvas = context.canvas;
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      paintNotchShadow(
        canvas,
        size,
        opacity: shadow.opacity,
        blurRadius: shadow.blurRadius,
      );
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

class _QuakyContentMeasure extends SingleChildRenderObjectWidget {
  const _QuakyContentMeasure({
    required this.geometry,
    required this.panelSize,
    required super.child,
  });

  final SurfaceGeometry geometry;
  final Size panelSize;

  @override
  _RenderQuakyContent createRenderObject(BuildContext context) {
    return _RenderQuakyContent(geometry: geometry);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderQuakyContent renderObject,
  ) {
    renderObject
      ..geometry = geometry
      ..panelSize = panelSize;
  }
}

class _RenderQuakyContent extends RenderProxyBox {
  _RenderQuakyContent({required this._geometry});

  SurfaceGeometry _geometry;
  Size _panelSize = Size.zero;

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

  BoxConstraints _contentConstraints() {
    final maxContent = geometry.maxContentSize;
    return BoxConstraints(
      maxWidth: maxContent.width,
      maxHeight: maxContent.height,
    );
  }

  @override
  void performLayout() {
    child!.layout(_contentConstraints(), parentUsesSize: true);
    final contentSize = child!.size;
    if (geometry.writeContentSize(contentSize)) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        geometry.flushContentSizeChange();
      });
    }
    size = constraints.constrain(contentSize);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    return constraints.constrain(child!.getDryLayout(_contentConstraints()));
  }
}
