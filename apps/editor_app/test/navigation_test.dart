import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:editor_app/navigation/app_navigation.dart';

void main() {
  test('Editor TabHistoryController handles step-by-step history and reset on Home', () {
    final hist = TabHistoryController(homeTab: 0);
    hist.pushTab(1);
    hist.pushTab(3);
    hist.pushTab(4);
    expect(hist.history, [0, 1, 3, 4]);
    expect(hist.pop(), 3);
    expect(hist.pop(), 1);
    expect(hist.pop(), 0);
    expect(hist.canPop, isFalse);

    hist.pushTab(2);
    hist.pushTab(0);
    expect(hist.history, [0]);
  });

  testWidgets('Editor AppNavigation shows exit confirmation only on Home root', (tester) async {
    int tab = 0;
    final hist = TabHistoryController(homeTab: 0);

    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: AppNavigation.navigatorKey,
        theme: ThemeData(pageTransitionsTheme: AppNavigation.pageTransitionsTheme),
        home: StatefulBuilder(
          builder: (ctx, setState) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              AppNavigation.handleRootBack(
                ctx,
                appTitle: 'EditGo Partner',
                tryPopNested: () {
                  if (hist.canPop) {
                    setState(() => tab = hist.pop());
                    return true;
                  }
                  return false;
                },
              );
            },
            child: Scaffold(
              body: EdgeSwipeBackScope(
                enabled: true,
                onSwipeBack: () => AppNavigation.handleRootBack(
                  ctx,
                  appTitle: 'EditGo Partner',
                  tryPopNested: () {
                    if (hist.canPop) {
                      setState(() => tab = hist.pop());
                      return true;
                    }
                    return false;
                  },
                ),
                child: Column(
                  children: [
                    Text('EditorTab:$tab'),
                    ElevatedButton(
                      onPressed: () => setState(() {
                        hist.pushTab(2);
                        tab = 2;
                      }),
                      child: const Text('Go Live'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Go Live'));
    await tester.pumpAndSettle();
    expect(find.text('EditorTab:2'), findsOneWidget);

    await tester.dragFrom(const Offset(8, 300), const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(find.text('EditorTab:0'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Exit EditGo Partner?'), findsOneWidget);
  });
}
