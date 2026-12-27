import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:editor_app/editor_dashboard_screen.dart';

void main() {
  testWidgets('All 5 bottom tabs render without layout or runtime crash', (tester) async {
    tester.view.physicalSize = const Size(427, 952);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: EditorDashboardScreen(editorName: 'kavin', editorEmail: 'kavin@editgo.in'),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);

    for (final label in ['Orders', 'Live Room', 'Earnings', 'Profile', 'Home']) {
      await tester.tap(find.text(label).last);
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'Failed on tab $label');
    }
  });
}
