import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:editgo/main.dart';

void main() {
  testWidgets('Smoke test for Login Screen', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const ProviderScope(child: EditGoUserApp()));

    // Verify that the Login button is present.
    expect(find.text('Login'), findsOneWidget);
    expect(find.text('EditGo'), findsOneWidget);
  });
}
