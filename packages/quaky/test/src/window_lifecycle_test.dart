import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/window_event.dart';
import 'package:quaky/src/window_lifecycle.dart';

Future<void> _completeTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 402));
}

void main() {
  testWidgets('emits expand events around the animation', (tester) async {
    final events = <QuakyWindowEvent>[];
    double? valueAtStart;
    var completed = 0;
    final lifecycle = WindowLifecycle(onExpandCompleted: () => completed++);
    lifecycle.addListener((event) {
      events.add(event);
      if (event is QuakyExpandStartedEvent) {
        valueAtStart = lifecycle.animation.value;
      }
    });

    lifecycle.expand(QuakyTransitionReason.pointer);
    expect(valueAtStart, 0);
    expect(events, [
      isA<QuakyExpandStartedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.pointer,
      ),
    ]);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 399));
    expect(events, hasLength(1));
    expect(completed, 0);

    await tester.pump(const Duration(milliseconds: 2));
    expect(events, [
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyExpandCompletedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.pointer,
      ),
    ]);
    expect(completed, 1);
  });

  testWidgets('emits collapse events around the animation', (tester) async {
    final events = <QuakyWindowEvent>[];
    double? valueAtStart;
    var completed = 0;
    final lifecycle = WindowLifecycle(onExpandCompleted: () => completed++);
    lifecycle.addListener((event) {
      events.add(event);
      if (event is QuakyCollapseStartedEvent) {
        valueAtStart = lifecycle.animation.value;
      }
    });
    lifecycle.expand(QuakyTransitionReason.api);
    await _completeTransition(tester);
    events.clear();
    completed = 0;

    lifecycle.collapse(QuakyTransitionReason.autoCollapse);
    expect(valueAtStart, 1);
    expect(events, [
      isA<QuakyCollapseStartedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.autoCollapse,
      ),
    ]);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 399));
    expect(events, hasLength(1));

    await tester.pump(const Duration(milliseconds: 2));
    expect(events, [
      isA<QuakyCollapseStartedEvent>(),
      isA<QuakyCollapseCompletedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.autoCollapse,
      ),
    ]);
    expect(completed, 0);
  });

  testWidgets('ignores transitions when already in the target state', (
    tester,
  ) async {
    final events = <QuakyWindowEvent>[];
    final lifecycle = WindowLifecycle(onExpandCompleted: () {});
    lifecycle.addListener(events.add);

    lifecycle.collapse(QuakyTransitionReason.api);
    expect(events, isEmpty);

    lifecycle.expand(QuakyTransitionReason.stateChange);
    lifecycle.expand(QuakyTransitionReason.api);
    expect(events, [isA<QuakyExpandStartedEvent>()]);

    await _completeTransition(tester);
    events.clear();
    lifecycle.expand(QuakyTransitionReason.api);
    expect(events, isEmpty);

    lifecycle.collapse(QuakyTransitionReason.api);
    lifecycle.collapse(QuakyTransitionReason.api);
    expect(events, [isA<QuakyCollapseStartedEvent>()]);

    await _completeTransition(tester);
    expect(events, [
      isA<QuakyCollapseStartedEvent>(),
      isA<QuakyCollapseCompletedEvent>(),
    ]);
  });

  testWidgets('reversing mid-transition omits the interrupted completion', (
    tester,
  ) async {
    final events = <QuakyWindowEvent>[];
    double? valueAtCollapseStart;
    var completed = 0;
    final lifecycle = WindowLifecycle(onExpandCompleted: () => completed++);
    lifecycle.addListener((event) {
      events.add(event);
      if (event is QuakyCollapseStartedEvent) {
        valueAtCollapseStart = lifecycle.animation.value;
      }
    });

    lifecycle.expand(QuakyTransitionReason.api);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    lifecycle.collapse(QuakyTransitionReason.autoCollapse);

    expect(valueAtCollapseStart, greaterThan(0));
    expect(valueAtCollapseStart, lessThan(1));
    expect(events, [
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyCollapseStartedEvent>(),
    ]);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(events, [
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyCollapseStartedEvent>(),
      isA<QuakyCollapseCompletedEvent>(),
    ]);
    expect(completed, 0);

    lifecycle.expand(QuakyTransitionReason.api);
    await _completeTransition(tester);
    events.clear();
    completed = 0;
    lifecycle.collapse(QuakyTransitionReason.api);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    lifecycle.expand(QuakyTransitionReason.pointer);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(events, [
      isA<QuakyCollapseStartedEvent>(),
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyExpandCompletedEvent>(),
    ]);
    expect(completed, 1);
  });

  testWidgets('completes when reversed immediately in expand started', (
    tester,
  ) async {
    final events = <QuakyWindowEvent>[];
    var completed = 0;
    late final WindowLifecycle lifecycle;
    var reversed = false;
    lifecycle = WindowLifecycle(onExpandCompleted: () => completed++);
    lifecycle.addListener((event) {
      events.add(event);
      if (event is QuakyExpandStartedEvent && !reversed) {
        reversed = true;
        lifecycle.collapse(QuakyTransitionReason.stateChange);
      }
    });

    lifecycle.expand(QuakyTransitionReason.api);

    expect(events, [
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyCollapseStartedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.stateChange,
      ),
      isA<QuakyCollapseCompletedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.stateChange,
      ),
    ]);
    expect(completed, 0);
    expect(lifecycle.animation.value, 0);
  });

  testWidgets('completes and focuses when expanded immediately in collapse', (
    tester,
  ) async {
    final events = <QuakyWindowEvent>[];
    var completed = 0;
    late final WindowLifecycle lifecycle;
    var reversed = false;
    lifecycle = WindowLifecycle(onExpandCompleted: () => completed++);
    lifecycle.addListener((event) {
      events.add(event);
      if (event is QuakyCollapseStartedEvent && !reversed) {
        reversed = true;
        lifecycle.expand(QuakyTransitionReason.pointer);
      }
    });
    lifecycle.expand(QuakyTransitionReason.api);
    await _completeTransition(tester);
    events.clear();
    completed = 0;

    lifecycle.collapse(QuakyTransitionReason.autoCollapse);

    expect(events, [
      isA<QuakyCollapseStartedEvent>(),
      isA<QuakyExpandStartedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.pointer,
      ),
      isA<QuakyExpandCompletedEvent>().having(
        (event) => event.reason,
        'reason',
        QuakyTransitionReason.pointer,
      ),
    ]);
    expect(completed, 1);
    expect(lifecycle.animation.value, 1);
  });

  testWidgets('carries the start reason through each transition', (
    tester,
  ) async {
    final events = <QuakyWindowEvent>[];
    final lifecycle = WindowLifecycle(onExpandCompleted: () {});
    lifecycle.addListener(events.add);

    lifecycle.expand(QuakyTransitionReason.stateChange);
    await _completeTransition(tester);
    lifecycle.collapse(QuakyTransitionReason.api);
    await _completeTransition(tester);

    expect(events.map((event) => event.reason).toList(), [
      QuakyTransitionReason.stateChange,
      QuakyTransitionReason.stateChange,
      QuakyTransitionReason.api,
      QuakyTransitionReason.api,
    ]);
  });

  testWidgets('stops notifying removed listeners', (tester) async {
    final events = <QuakyWindowEvent>[];
    final lifecycle = WindowLifecycle(onExpandCompleted: () {});
    void listener(QuakyWindowEvent event) => events.add(event);

    lifecycle.addListener(listener);
    lifecycle.removeListener(listener);
    lifecycle.expand(QuakyTransitionReason.api);
    await _completeTransition(tester);
    lifecycle.collapse(QuakyTransitionReason.api);
    await _completeTransition(tester);

    expect(events, isEmpty);
  });

  testWidgets('keeps notifying when a listener removes itself', (tester) async {
    final first = <QuakyWindowEvent>[];
    final second = <QuakyWindowEvent>[];
    final lifecycle = WindowLifecycle(onExpandCompleted: () {});
    late void Function(QuakyWindowEvent) removing;
    removing = (event) {
      first.add(event);
      lifecycle.removeListener(removing);
    };
    lifecycle.addListener(removing);
    lifecycle.addListener(second.add);

    lifecycle.expand(QuakyTransitionReason.api);
    await _completeTransition(tester);
    lifecycle.collapse(QuakyTransitionReason.api);
    await _completeTransition(tester);

    expect(first, [isA<QuakyExpandStartedEvent>()]);
    expect(second, [
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyExpandCompletedEvent>(),
      isA<QuakyCollapseStartedEvent>(),
      isA<QuakyCollapseCompletedEvent>(),
    ]);
  });

  testWidgets('reports a throwing listener and continues notifying', (
    tester,
  ) async {
    final errors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = previousOnError);

    final events = <QuakyWindowEvent>[];
    final lifecycle = WindowLifecycle(onExpandCompleted: () {});
    lifecycle.addListener((event) => throw StateError('listener failed'));
    lifecycle.addListener(events.add);

    lifecycle.expand(QuakyTransitionReason.api);
    expect(events, [isA<QuakyExpandStartedEvent>()]);
    await _completeTransition(tester);
    expect(events, [
      isA<QuakyExpandStartedEvent>(),
      isA<QuakyExpandCompletedEvent>(),
    ]);
    expect(errors, hasLength(2));
  });
}
