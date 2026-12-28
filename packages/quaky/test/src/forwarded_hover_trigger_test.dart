import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/forwarded_hover_trigger.dart';

const _triggerBounds = Rect.fromLTWH(780, 0, 360, 1);
const _inside = Offset(800, 0);
const _outside = Offset(800, 100);

class _Fixture {
  _Fixture({this.cursor = _outside});

  Offset cursor;
  int hoverCount = 0;

  late final ForwardedHoverTrigger trigger = ForwardedHoverTrigger(
    onHover: () => hoverCount++,
    cursorPosition: () => cursor,
  );

  void moveTo(Offset value) {
    cursor = value;
  }

  void hover() {
    GestureBinding.instance.pointerRouter.route(
      const PointerHoverEvent(position: _inside),
    );
  }

  void remove() {
    GestureBinding.instance.pointerRouter.route(
      const PointerRemovedEvent(position: _inside),
    );
  }
}

void main() {
  testWidgets('expands after dwelling inside for 250ms', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 249));
    expect(fixture.hoverCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('does not reset dwell while moving inside', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 100));
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 149));
    expect(fixture.hoverCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('waits for leave when the cursor is inside on enable', (
    tester,
  ) async {
    final fixture = _Fixture(cursor: _inside);
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 300));
    expect(fixture.hoverCount, 0);

    fixture.moveTo(_outside);
    await tester.pump(const Duration(milliseconds: 49));
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 0);

    fixture.moveTo(_outside);
    await tester.pump(const Duration(milliseconds: 50));
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 249));
    expect(fixture.hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('keeps dwell when a synthetic removal arrives inside', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 100));
    fixture.remove();
    await tester.pump(const Duration(milliseconds: 149));
    expect(fixture.hoverCount, 0);

    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('clears dwell on removal once the cursor is outside', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 100));
    fixture.moveTo(_outside);
    fixture.remove();
    await tester.pump(const Duration(milliseconds: 100));
    fixture.moveTo(_inside);
    await tester.pump(const Duration(milliseconds: 100));
    expect(fixture.hoverCount, 0);

    fixture.hover();
    await tester.pump(const Duration(milliseconds: 249));
    expect(fixture.hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('confirms leave on removal while waiting to expand', (
    tester,
  ) async {
    final fixture = _Fixture(cursor: _inside);
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_outside);
    fixture.remove();
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 249));
    expect(fixture.hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('dwell expiry does not expand after the cursor left', (
    tester,
  ) async {
    final fixture = _Fixture();
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 100));
    fixture.moveTo(_outside);
    await tester.pump(const Duration(milliseconds: 150));
    expect(fixture.hoverCount, 0);

    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 249));
    expect(fixture.hoverCount, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(fixture.hoverCount, 1);
  });

  testWidgets('disable cancels dwell and ignores events', (tester) async {
    final fixture = _Fixture();
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 100));
    fixture.trigger.disable();
    await tester.pump(const Duration(milliseconds: 300));
    expect(fixture.hoverCount, 0);

    fixture.hover();
    await tester.pump(const Duration(milliseconds: 300));
    expect(fixture.hoverCount, 0);
  });

  testWidgets('disable cancels leave check', (tester) async {
    final fixture = _Fixture(cursor: _inside);
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.trigger.disable();
    await tester.pump(const Duration(milliseconds: 100));
  });

  testWidgets('re-enable re-evaluates the cursor position', (tester) async {
    final fixture = _Fixture(cursor: _inside);
    addTearDown(fixture.trigger.disable);

    fixture.trigger.enable(_triggerBounds);
    fixture.trigger.disable();
    fixture.moveTo(_outside);
    fixture.trigger.enable(_triggerBounds);

    fixture.moveTo(_inside);
    fixture.hover();
    await tester.pump(const Duration(milliseconds: 250));
    expect(fixture.hoverCount, 1);
  });
}
