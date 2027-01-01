/// Why an expand or collapse transition started.
enum QuakyTransitionReason {
  /// The pointer hovered over the collapsed window.
  pointer,

  /// The auto-collapse timer expired after the pointer left the window.
  autoCollapse,

  /// The application called `expand()` or `collapse()`.
  api,

  /// A window state change such as pinning or keeping collapsed triggered it.
  stateChange,
}

/// An event emitted when the window starts or completes a transition.
sealed class QuakyWindowEvent {
  const QuakyWindowEvent({required this.reason});

  final QuakyTransitionReason reason;
}

final class QuakyExpandStartedEvent extends QuakyWindowEvent {
  const QuakyExpandStartedEvent({required super.reason});
}

final class QuakyExpandCompletedEvent extends QuakyWindowEvent {
  const QuakyExpandCompletedEvent({required super.reason});
}

final class QuakyCollapseStartedEvent extends QuakyWindowEvent {
  const QuakyCollapseStartedEvent({required super.reason});
}

final class QuakyCollapseCompletedEvent extends QuakyWindowEvent {
  const QuakyCollapseCompletedEvent({required super.reason});
}

typedef QuakyWindowEventListener = void Function(QuakyWindowEvent event);
