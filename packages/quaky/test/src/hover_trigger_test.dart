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
    final trigger = HoverTrigger(onHover: () => hoverCount++);
    addTearDown(trigger.disable);

    trigger.enable();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 249));
    expect(hoverCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(hoverCount, 1);
  });

  testWidgets('does not reset dwell while moving inside', (tester) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++);
    addTearDown(trigger.disable);

    trigger.enable();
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
    final trigger = HoverTrigger(onHover: () => hoverCount++);
    addTearDown(trigger.disable);

    trigger.enable();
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

  testWidgets('waits for leave when the pointer is inside on enable', (
    tester,
  ) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++);
    addTearDown(trigger.disable);

    _dispatch(const PointerHoverEvent(position: _inside));
    trigger.enable();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 300));
    expect(hoverCount, 0);

    _dispatch(const PointerRemovedEvent(position: _outside));
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 249));
    expect(hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(hoverCount, 1);
  });

  testWidgets(
    'ignores initial PointerAddedEvent when seeded inside on enable',
    (tester) async {
      var hoverCount = 0;
      final trigger = HoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      trigger.enable(pointerInside: true);
      _dispatch(const PointerAddedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 300));
      expect(hoverCount, 0);

      _dispatch(const PointerRemovedEvent(position: _outside));
      _dispatch(const PointerAddedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    },
  );

  testWidgets('disable cancels dwell and re-enable re-evaluates presence', (
    tester,
  ) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++);
    addTearDown(trigger.disable);

    trigger.enable();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 100));
    trigger.disable();
    await tester.pump(const Duration(milliseconds: 300));
    expect(hoverCount, 0);

    trigger.enable();
    _dispatch(const PointerHoverEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 300));
    expect(hoverCount, 0);

    _dispatch(const PointerRemovedEvent(position: _outside));
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 250));
    expect(hoverCount, 1);
  });

  testWidgets('tracks pointer events while disabled', (tester) async {
    var hoverCount = 0;
    final trigger = HoverTrigger(onHover: () => hoverCount++);
    addTearDown(trigger.disable);

    trigger.enable();
    _dispatch(const PointerAddedEvent(position: _inside));
    trigger.disable();
    _dispatch(const PointerRemovedEvent(position: _outside));
    trigger.enable();
    _dispatch(const PointerAddedEvent(position: _inside));
    await tester.pump(const Duration(milliseconds: 249));
    expect(hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(hoverCount, 1);
  });
}
