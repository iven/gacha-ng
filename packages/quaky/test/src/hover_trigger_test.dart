import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/hover_trigger.dart';

const _inside = Offset(800, 0);
const _outside = Offset(800, 100);

void _dispatch(PointerEvent event) {
  GestureBinding.instance.pointerRouter.route(event);
}

void main() {
  testWidgets('starts dwell on PointerAddedEvent and expands after 250ms', (
    tester,
  ) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++, onLeave: () {});
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 249));
    expect(hoverCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(hoverCount, 1);
  });

  testWidgets('does not reset dwell while moving inside', (tester) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++, onLeave: () {});
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerHoverEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 100));
    _dispatch(const PointerHoverEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 149));
    expect(hoverCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(hoverCount, 1);
  });

  testWidgets('cancels dwell on leave and starts over on re-entry', (
    tester,
  ) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++, onLeave: () {});
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 100));
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump(const Duration(milliseconds: 200));
    expect(hoverCount, 0);

    _dispatch(const PointerHoverEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 249));
    expect(hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(hoverCount, 1);
  });

  testWidgets('disable cancels dwell and ignores pointer events', (
    tester,
  ) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++, onLeave: () {});
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 100));
    trigger.disable();
    _dispatch(const PointerRemovedEvent(position: _outside));
    _dispatch(const PointerHoverEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 300));
    expect(hoverCount, 0);
  });

  testWidgets('starts collapse timer on leave and collapses after 1s', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 999));
    expect(leaveCount, 0);

    await tester.pump(const Duration(milliseconds: 2));
    expect(leaveCount, 1);
  });

  testWidgets('uses the configured auto-collapse delay', (tester) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () => leaveCount++,
      autoCollapseDelay: const Duration(seconds: 2),
    );
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1999));
    expect(leaveCount, 0);

    await tester.pump(const Duration(milliseconds: 2));
    expect(leaveCount, 1);
  });

  testWidgets('collapses on the next tick with a zero delay', (tester) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () => leaveCount++,
      autoCollapseDelay: Duration.zero,
    );
    addTearDown(trigger.disable);
    final values = <double>[];
    trigger.autoCollapseRemaining.addListener(() {
      values.add(trigger.autoCollapseRemaining.value);
    });

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    expect(trigger.autoCollapseRemaining.value, 1);
    await tester.pump(Duration.zero);
    expect(leaveCount, 1);
    expect(trigger.autoCollapseRemaining.value, 1);
    expect(values, isEmpty);
  });

  testWidgets('cancels collapse timer on re-entry', (tester) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    _dispatch(const PointerHoverEvent(position: _inside));
    expect(trigger.autoCollapseRemaining.value, 1);
    await tester.pump(const Duration(milliseconds: 600));
    expect(leaveCount, 0);
  });

  testWidgets('switching mode cancels pending timer', (tester) async {
    var hoverCount = 0;
    var leaveCount = 0;
    final trigger = HoverTrigger(
      onHover: () => hoverCount++,
      onLeave: () => leaveCount++,
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 100));
    trigger.watchLeave();
    await tester.pump(const Duration(milliseconds: 300));
    expect(hoverCount, 0);

    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    trigger.watchHover();
    expect(trigger.autoCollapseRemaining.value, 1);
    await tester.pump(const Duration(milliseconds: 1000));
    expect(leaveCount, 0);
  });

  testWidgets('disable cancels collapse timer and ignores pointer events', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    trigger.disable();
    expect(trigger.autoCollapseRemaining.value, 1);
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump(const Duration(milliseconds: 1000));
    expect(leaveCount, 0);
  });

  testWidgets('reports hovering changes only when state changes', (
    tester,
  ) async {
    final hovering = <bool>[];
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () {},
      onHoveringChanged: hovering.add,
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    expect(hovering, [true]);

    _dispatch(const PointerHoverEvent(position: _inside));
    expect(hovering, [true]);

    _dispatch(const PointerRemovedEvent(position: _outside));
    expect(hovering, [true, false]);

    _dispatch(const PointerRemovedEvent(position: _outside));
    expect(hovering, [true, false]);
  });

  testWidgets('preserves hovering state when switching modes', (tester) async {
    final hovering = <bool>[];
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () {},
      onHoveringChanged: hovering.add,
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    trigger.watchLeave();
    expect(hovering, [true]);

    _dispatch(const PointerHoverEvent(position: _inside));
    expect(hovering, [true]);

    _dispatch(const PointerRemovedEvent(position: _outside));
    trigger.watchHover();
    expect(hovering, [true, false]);

    _dispatch(const PointerHoverEvent(position: _inside));
    expect(hovering, [true, false, true]);
  });

  testWidgets('disable resets hovering state', (tester) async {
    final hovering = <bool>[];
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () {},
      onHoveringChanged: hovering.add,
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    expect(hovering, [true]);

    trigger.disable();
    expect(hovering, [true, false]);

    _dispatch(const PointerHoverEvent(position: _inside));
    expect(hovering, [true, false]);

    trigger.watchHover();
    _dispatch(const PointerHoverEvent(position: _inside));
    expect(hovering, [true, false, true]);
  });

  testWidgets('ignores pointer events outside the notch outline', (
    tester,
  ) async {
    var hoverCount = 0;
    var leaveCount = 0;
    final pointers = <Offset?>[];
    final trigger = HoverTrigger(
      onHover: () => hoverCount++,
      onLeave: () => leaveCount++,
      isInside: (position) => position.dx < 480,
      onPointer: (position) {
        pointers.add(position);
        return true;
      },
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerHoverEvent(position: Offset(600, 10)));
    await tester.pump(const Duration(milliseconds: 250));
    expect(hoverCount, 0);
    expect(pointers, [const Offset(600, 10)]);

    _dispatch(const PointerHoverEvent(position: Offset(100, 10)));
    await tester.pump(const Duration(milliseconds: 250));
    expect(hoverCount, 1);
    expect(pointers, [const Offset(600, 10), const Offset(100, 10)]);
    expect(leaveCount, 0);

    trigger.watchLeave();
    _dispatch(const PointerHoverEvent(position: Offset(600, 10)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1001));
    expect(leaveCount, 1);
    expect(pointers, [
      const Offset(600, 10),
      const Offset(100, 10),
      const Offset(600, 10),
    ]);
  });

  testWidgets('reports pointer removal', (tester) async {
    final pointers = <Offset?>[];
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () {},
      onPointer: (position) {
        pointers.add(position);
        return true;
      },
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    _dispatch(const PointerRemovedEvent(position: _outside));
    expect(pointers, [_inside, null]);
  });

  testWidgets('ignores consumed pointer removal and keeps dwell running', (
    tester,
  ) async {
    var hoverCount = 0;
    var consume = true;
    final pointers = <Offset?>[];
    final hovering = <bool>[];
    final trigger = HoverTrigger(
      onHover: () => hoverCount++,
      onLeave: () {},
      onHoveringChanged: hovering.add,
      onPointer: (position) {
        pointers.add(position);
        if (position != null) return true;
        final consumed = consume;
        consume = false;
        return !consumed;
      },
    );
    addTearDown(trigger.disable);

    trigger.watchHover();
    _dispatch(const PointerAddedEvent(position: _inside));
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump(const Duration(milliseconds: 250));
    expect(hoverCount, 1);
    expect(pointers, [_inside, null]);
    expect(hovering, [true]);

    _dispatch(const PointerRemovedEvent(position: _outside));
    expect(pointers, [_inside, null, null]);
    expect(hovering, [true, false]);
  });

  testWidgets('consumed pointer removal does not start collapse timer', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(
      onHover: () {},
      onLeave: () => leaveCount++,
      onPointer: (position) => position != null,
    );
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerHoverEvent(position: _inside));
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump(const Duration(milliseconds: 1000));
    expect(leaveCount, 0);
  });

  testWidgets('scheduleLeave starts collapse timer in leave mode', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    trigger.scheduleLeave();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 999));
    expect(leaveCount, 0);

    await tester.pump(const Duration(milliseconds: 2));
    expect(leaveCount, 1);
  });

  testWidgets('scheduleLeave uses the current auto-collapse delay', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    trigger.autoCollapseDelay = const Duration(seconds: 2);
    trigger.scheduleLeave();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1999));
    expect(leaveCount, 0);

    await tester.pump(const Duration(milliseconds: 2));
    expect(leaveCount, 1);
  });

  testWidgets('scheduleLeave restarts a pending collapse timer', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 900));
    trigger.scheduleLeave();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(leaveCount, 0);

    await tester.pump(const Duration(milliseconds: 899));
    expect(leaveCount, 0);
    await tester.pump(const Duration(milliseconds: 2));
    expect(leaveCount, 1);
  });

  testWidgets('re-entry cancels collapse timer started by scheduleLeave', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    trigger.scheduleLeave();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    _dispatch(const PointerHoverEvent(position: _inside));
    expect(trigger.autoCollapseRemaining.value, 1);
    await tester.pump(const Duration(milliseconds: 600));
    expect(leaveCount, 0);
  });

  testWidgets('scheduleLeave does nothing outside leave mode', (tester) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.scheduleLeave();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(leaveCount, 0);

    trigger.watchHover();
    trigger.scheduleLeave();
    await tester.pump(const Duration(milliseconds: 1000));
    expect(leaveCount, 0);
  });

  testWidgets('reports whether the pointer is inside', (tester) async {
    final trigger = HoverTrigger(onHover: () {}, onLeave: () {});
    addTearDown(trigger.disable);

    trigger.watchLeave();
    expect(trigger.isHovering, isFalse);

    _dispatch(const PointerHoverEvent(position: _inside));
    expect(trigger.isHovering, isTrue);

    _dispatch(const PointerRemovedEvent(position: _outside));
    expect(trigger.isHovering, isFalse);
    trigger.watchHover();
  });

  testWidgets('reports the remaining auto-collapse fraction', (tester) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);
    expect(trigger.autoCollapseRemaining.value, 1);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    expect(trigger.autoCollapseRemaining.value, 1);

    await tester.pump(const Duration(milliseconds: 500));
    expect(trigger.autoCollapseRemaining.value, closeTo(0.5, 1e-9));
    expect(leaveCount, 0);

    await tester.pump(const Duration(milliseconds: 501));
    expect(leaveCount, 1);
    expect(trigger.autoCollapseRemaining.value, 0);
  });

  testWidgets(
    'scheduleLeave restarts the remaining fraction with a new delay',
    (tester) async {
      var leaveCount = 0;
      final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
      addTearDown(trigger.disable);

      trigger.watchLeave();
      _dispatch(const PointerRemovedEvent(position: _outside));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(trigger.autoCollapseRemaining.value, closeTo(0.6, 1e-9));

      trigger.autoCollapseDelay = const Duration(seconds: 2);
      trigger.scheduleLeave();
      expect(trigger.autoCollapseRemaining.value, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      expect(trigger.autoCollapseRemaining.value, closeTo(0.5, 1e-9));
      expect(leaveCount, 0);

      await tester.pump(const Duration(milliseconds: 1001));
      expect(leaveCount, 1);
    },
  );

  testWidgets('does not start auto-collapse while disabled', (tester) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.autoCollapseEnabled = false;
    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    trigger.scheduleLeave();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(leaveCount, 0);
    expect(trigger.autoCollapseRemaining.value, 1);

    trigger.autoCollapseEnabled = true;
    trigger.scheduleLeave();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1001));
    expect(leaveCount, 1);
  });

  testWidgets('disabling auto-collapse cancels a running countdown', (
    tester,
  ) async {
    var leaveCount = 0;
    final trigger = HoverTrigger(onHover: () {}, onLeave: () => leaveCount++);
    addTearDown(trigger.disable);

    trigger.watchLeave();
    _dispatch(const PointerRemovedEvent(position: _outside));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(trigger.autoCollapseRemaining.value, closeTo(0.5, 1e-9));

    trigger.autoCollapseEnabled = false;
    expect(trigger.autoCollapseRemaining.value, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(leaveCount, 0);
    expect(trigger.autoCollapseRemaining.value, 1);
  });
}
