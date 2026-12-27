import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:editgo/auth_screen.dart';

void main() {
  testWidgets('EditGo User Auth screen renders Sign In & Forgot Password', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: AuthScreen()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Forgot Password?'), findsOneWidget);
  });
}
