import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:admin_portal/admin_auth_screen.dart';

void main() {
  testWidgets('EditGo Admin Auth screen renders Sign In form', (WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: AdminAuthScreen()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byType(TextFormField), findsWidgets);
    expect(find.byType(ElevatedButton), findsOneWidget);
  });
}
