# quaky

Drop-down top window host for Flutter desktop.

On Linux, run with `GDK_BACKEND=x11` and a compositing manager.

## Runner setup

quaky controls when the window is visible. The Linux and Windows runners must
leave the window hidden until quaky shows it: do not show the window from the
first Flutter frame on Linux, and do not schedule `Show()` from a next-frame
callback on Windows. The Linux runner must give the window an RGBA visual,
set it `app-paintable` before realizing it, and set the Flutter view background
to transparent.
