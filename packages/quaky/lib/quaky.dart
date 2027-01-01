/// Drop-down top window host for Flutter desktop.
library;

export 'src/quaky_surface.dart' show QuakySurface;
export 'src/surface_geometry.dart' show SurfaceGeometry;
export 'src/window_event.dart'
    show
        QuakyCollapseCompletedEvent,
        QuakyCollapseStartedEvent,
        QuakyExpandCompletedEvent,
        QuakyExpandStartedEvent,
        QuakyTransitionReason,
        QuakyWindowEvent,
        QuakyWindowEventListener;
export 'src/window_host.dart' show QuakyWindowHost;
export 'src/window_shadow.dart' show NotchShadowStyle;
