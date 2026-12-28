import 'dart:ui';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quaky/src/hover_trigger.dart';

const _triggerBounds = Rect.fromLTWH(780, 0, 360, 1);
const _inside = Offset(800, 0);
const _outside = Offset(800, 100);

void _dispatch(PointerEvent event) {
  GestureBinding.instance.pointerRouter.route(event);
}

void main() {
  group('EventHoverTrigger', () {
    testWidgets('starts dwell on PointerAddedEvent and expands after 250ms', (
      tester,
    ) async {
      var hoverCount = 0;
      final trigger = EventHoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      _dispatch(const PointerAddedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);

      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('does not reset dwell while moving inside', (tester) async {
      var hoverCount = 0;
      final trigger = EventHoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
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
      final trigger = EventHoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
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
      final trigger = EventHoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      _dispatch(const PointerHoverEvent(position: _inside));
      trigger.enable(_triggerBounds);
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

    testWidgets('disable cancels dwell and re-enable re-evaluates presence', (
      tester,
    ) async {
      var hoverCount = 0;
      final trigger = EventHoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      _dispatch(const PointerAddedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 100));
      trigger.disable();
      await tester.pump(const Duration(milliseconds: 300));
      expect(hoverCount, 0);

      trigger.enable(_triggerBounds);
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
      final trigger = EventHoverTrigger(onHover: () => hoverCount++);
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      _dispatch(const PointerAddedEvent(position: _inside));
      trigger.disable();
      _dispatch(const PointerRemovedEvent(position: _outside));
      trigger.enable(_triggerBounds);
      _dispatch(const PointerAddedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });
  });

  group('ForwardedHoverTrigger', () {
    testWidgets('expands after dwelling inside for 250ms', (tester) async {
      var cursor = _outside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);

      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('does not reset dwell while moving inside', (tester) async {
      var cursor = _outside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 100));
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 149));
      expect(hoverCount, 0);

      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('waits for leave when the cursor is inside on enable', (
      tester,
    ) async {
      var cursor = _inside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 300));
      expect(hoverCount, 0);

      cursor = _outside;
      await tester.pump(const Duration(milliseconds: 49));
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 0);

      cursor = _outside;
      await tester.pump(const Duration(milliseconds: 50));
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('keeps dwell when a synthetic removal arrives inside', (
      tester,
    ) async {
      var cursor = _outside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 100));
      _dispatch(const PointerRemovedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 149));
      expect(hoverCount, 0);

      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('clears dwell on removal once the cursor is outside', (
      tester,
    ) async {
      var cursor = _inside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 100));
      cursor = _outside;
      _dispatch(const PointerRemovedEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 300));
      expect(hoverCount, 0);

      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('confirms leave on removal while waiting to expand', (
      tester,
    ) async {
      var cursor = _inside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      cursor = _outside;
      _dispatch(const PointerRemovedEvent(position: _inside));
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('dwell expiry does not expand after the cursor left', (
      tester,
    ) async {
      var cursor = _outside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 100));
      cursor = _outside;
      await tester.pump(const Duration(milliseconds: 150));
      expect(hoverCount, 0);

      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 249));
      expect(hoverCount, 0);
      await tester.pump(const Duration(milliseconds: 1));
      expect(hoverCount, 1);
    });

    testWidgets('disable cancels dwell and ignores events', (tester) async {
      var cursor = _outside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 100));
      trigger.disable();
      await tester.pump(const Duration(milliseconds: 300));
      expect(hoverCount, 0);

      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 300));
      expect(hoverCount, 0);
    });

    testWidgets('disable cancels leave check', (tester) async {
      final trigger = ForwardedHoverTrigger(
        onHover: () {},
        cursorPosition: () => _inside,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      trigger.disable();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('re-enable re-evaluates the cursor position', (tester) async {
      var cursor = _inside;
      var hoverCount = 0;
      final trigger = ForwardedHoverTrigger(
        onHover: () => hoverCount++,
        cursorPosition: () => cursor,
      );
      addTearDown(trigger.disable);

      trigger.enable(_triggerBounds);
      trigger.disable();
      cursor = _outside;
      trigger.enable(_triggerBounds);

      cursor = _inside;
      _dispatch(const PointerHoverEvent(position: _inside));
      await tester.pump(const Duration(milliseconds: 250));
      expect(hoverCount, 1);
    });
  });
}
