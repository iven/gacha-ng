import 'package:flutter/foundation.dart'
    show ErrorDescription, FlutterError, FlutterErrorDetails, VoidCallback;
import 'package:flutter/widgets.dart' show Animation;

import 'window_event.dart';
import 'window_transition.dart';

class WindowLifecycle {
  WindowLifecycle({required this.onExpandCompleted}) {
    _transition = WindowTransition(
      onCompleted: _handleTransitionCompleted,
      onDismissed: _handleTransitionDismissed,
    );
  }

  final VoidCallback onExpandCompleted;
  final List<QuakyWindowEventListener> _listeners = [];

  late final WindowTransition _transition;
  bool _expanded = false;
  QuakyTransitionReason? _reason;
  int _start = 0;

  Animation<double> get animation => _transition.animation;

  bool get isExpanded => _expanded;

  void addListener(QuakyWindowEventListener listener) {
    _listeners.add(listener);
  }

  void removeListener(QuakyWindowEventListener listener) {
    _listeners.remove(listener);
  }

  void expand(QuakyTransitionReason reason) {
    if (_expanded) return;
    _expanded = true;
    _reason = reason;
    final start = ++_start;
    _emit(QuakyExpandStartedEvent(reason: reason));
    if (_start != start) return;
    _transition.expand();
  }

  void collapse(QuakyTransitionReason reason) {
    if (!_expanded) return;
    _expanded = false;
    _reason = reason;
    final start = ++_start;
    _emit(QuakyCollapseStartedEvent(reason: reason));
    if (_start != start) return;
    _transition.collapse();
  }

  void _handleTransitionCompleted() {
    onExpandCompleted();
    _emit(QuakyExpandCompletedEvent(reason: _reason!));
  }

  void _handleTransitionDismissed() {
    _emit(QuakyCollapseCompletedEvent(reason: _reason!));
  }

  void _emit(QuakyWindowEvent event) {
    for (final listener in List.of(_listeners)) {
      try {
        listener(event);
      } catch (exception, stack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: exception,
            stack: stack,
            library: 'quaky',
            context: ErrorDescription(
              'while notifying a window event listener',
            ),
          ),
        );
      }
    }
  }
}
