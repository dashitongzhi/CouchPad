import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lazydeck/ui/touchpad_panel.dart';
import 'package:lazydeck/protocol/frame.dart';

void main() {
  testWidgets(
    'cancel never clicks and a drag flushes movement before release',
    (tester) async {
      final events = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TouchpadPanel(
              sensitivity: 1,
              naturalScroll: true,
              isConnected: true,
              onButton: (button, action) => events.add('button $action'),
              onMove: (x, y) => events.add('move'),
              onScroll: (x, y) => events.add('scroll'),
              onGestureAction: events.add,
            ),
          ),
        ),
      );
      const center = Offset(200, 200);
      final cancelled = await tester.startGesture(center);
      await cancelled.cancel();
      expect(events, isEmpty);
      final drag = await tester.startGesture(center);
      await tester.pump(const Duration(milliseconds: 650));
      await drag.moveBy(const Offset(18, 0));
      await drag.up();
      expect(events, [
        'button ${MouseButtonAction.down}',
        'move',
        'button ${MouseButtonAction.up}',
      ]);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
