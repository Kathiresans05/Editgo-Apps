import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:editor_app/editor_auth_screen.dart';

void main() {
  testWidgets('EditGo Partner Auth screen renders Sign In & Forgot Password', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: EditorAuthScreen()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Editor Sign In'), findsOneWidget);
    expect(find.text('Join as Editor'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
  });
}
