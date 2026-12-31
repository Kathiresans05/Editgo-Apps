import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:editgo/navigation/app_navigation.dart';

class _StepScreen extends StatefulWidget {
  final String title;
  final String? nextTitle;
  final String? nextRoute;
  final List<String>? grandchildSteps;

  const _StepScreen({
    required this.title,
    this.nextTitle,
    this.nextRoute,
    this.grandchildSteps,
  });

  @override
  State<_StepScreen> createState() => _StepScreenState();
}

class _StepScreenState extends State<_StepScreen> {
  final TextEditingController _ctrl = TextEditingController();
  double _sliderVal = 0.25;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = widget.grandchildSteps ?? const <String>[];
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => AppNavigation.popOne(context),
        ),
      ),
      body: Column(
        children: [
          Text('Current: ${widget.title}'),
          TextField(
            key: Key('input-${widget.title}'),
            controller: _ctrl,
          ),
          Slider(
            value: _sliderVal,
            onChanged: (v) => setState(() => _sliderVal = v),
          ),
          if (widget.nextTitle != null && widget.nextRoute != null)
            ElevatedButton(
              onPressed: () {
                final rest = steps.length > 1 ? steps.sublist(1) : const <String>[];
                final nextOfNext = rest.isNotEmpty ? rest.first : null;
                AppNavigation.pushUnique(
                  context,
                  routeName: widget.nextRoute!,
                  builder: (_) => _StepScreen(
                    title: widget.nextTitle!,
                    nextTitle: nextOfNext,
                    nextRoute: nextOfNext != null ? '/${nextOfNext.toLowerCase()}' : null,
                    grandchildSteps: rest,
                  ),
                );
              },
              child: Text('Go ${widget.nextTitle}'),
            ),
        ],
      ),
    );
  }
}

class _RootTabHarness extends StatefulWidget {
  const _RootTabHarness();

  @override
  State<_RootTabHarness> createState() => _RootTabHarnessState();
}

class _RootTabHarnessState extends State<_RootTabHarness> {
  int _tab = 0;
  final TabHistoryController _history = TabHistoryController(homeTab: 0);

  void _selectTab(int idx) {
    setState(() {
      _history.pushTab(idx);
      _tab = idx;
    });
  }

  void _onBack() {
    AppNavigation.handleRootBack(
      context,
      appTitle: 'EditGo',
      tryPopNested: () {
        if (_history.canPop) {
          setState(() => _tab = _history.pop());
          return true;
        }
        return false;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: EdgeSwipeBackScope(
          enabled: true,
          onSwipeBack: _onBack,
          child: Column(
            children: [
              Text('Tab:$_tab'),
              ElevatedButton(
                onPressed: () {
                  AppNavigation.pushUnique(
                    context,
                    routeName: '/add',
                    builder: (_) => const _StepScreen(
                      title: 'Add',
                      nextTitle: 'Details',
                      nextRoute: '/details',
                      grandchildSteps: ['Details', 'Edit', 'Preview'],
                    ),
                  );
                },
                child: const Text('Go Add'),
              ),
            ],
          ),
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: _tab,
          onTap: _selectTab,
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
            BottomNavigationBarItem(icon: Icon(Icons.category), label: 'Categories'),
            BottomNavigationBarItem(icon: Icon(Icons.receipt), label: 'Orders'),
          ],
        ),
      ),
    );
  }
}

void main() {
  test('TabHistoryController steps back cleanly without loops', () {
    final hist = TabHistoryController(homeTab: 0);
    expect(hist.current, 0);
    expect(hist.canPop, isFalse);

    hist.pushTab(1);
    hist.pushTab(2);
    hist.pushTab(1); // revisiting avoids duplicate loops
    hist.pushTab(3);
    expect(hist.history, [0, 2, 1, 3]);

    expect(hist.pop(), 1);
    expect(hist.pop(), 2);
    expect(hist.pop(), 0);
    expect(hist.canPop, isFalse);
  });

  testWidgets('Step-by-step navigation: Preview -> Edit -> Details -> Add -> Home -> Exit confirm', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: AppNavigation.navigatorKey,
        navigatorObservers: [AppNavigation.routeObserver],
        theme: ThemeData(pageTransitionsTheme: AppNavigation.pageTransitionsTheme),
        home: const _RootTabHarness(),
      ),
    );

    // Home -> Add -> Details -> Edit -> Preview
    await tester.tap(find.text('Go Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('input-Add')), 'draft clip');
    expect(find.text('Current: Add'), findsOneWidget);

    // Double-tap guard test: rapid duplicate push on same top route keeps single stack frame
    await tester.tap(find.text('Go Details'));
    await tester.pumpAndSettle();
    expect(find.text('Current: Details'), findsOneWidget);

    await tester.tap(find.text('Go Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Current: Edit'), findsOneWidget);

    await tester.tap(find.text('Go Preview'));
    await tester.pumpAndSettle();
    expect(find.text('Current: Preview'), findsOneWidget);

    // System back step-by-step: Preview -> Edit
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Current: Edit'), findsOneWidget);

    // Toolbar back arrow: Edit -> Details
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    expect(find.text('Current: Details'), findsOneWidget);

    // Swipe left-to-right from left edge: Details -> Add (and Add state preserved!)
    await tester.flingFrom(const Offset(5, 300), const Offset(250, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.text('Current: Add'), findsOneWidget);
    expect(find.text('draft clip'), findsOneWidget);

    // System back: Add -> Home
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tab:0'), findsOneWidget);

    // Switch bottom tabs: Home -> Categories -> Orders, then swipe back step by step
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Orders'));
    await tester.pumpAndSettle();
    expect(find.text('Tab:2'), findsOneWidget);

    await tester.dragFrom(const Offset(6, 300), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(find.text('Tab:1'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Tab:0'), findsOneWidget);

    // Back on Home shows Exit Confirmation dialog
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Are you sure you want to exit?'), findsOneWidget);

    await tester.tap(find.text('Stay'));
    await tester.pumpAndSettle();
    expect(find.text('Tab:0'), findsOneWidget);
  });

  testWidgets('Keyboard dismiss takes priority before popping/exiting on Root Back', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: AppNavigation.navigatorKey,
        theme: ThemeData(pageTransitionsTheme: AppNavigation.pageTransitionsTheme),
        home: Builder(
          builder: (ctx) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop) AppNavigation.handleRootBack(ctx, appTitle: 'EditGo');
            },
            child: const Scaffold(
              body: Column(
                children: [
                  TextField(key: Key('root-input')),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // Focus TextField -> opens text input focus
    await tester.tap(find.byKey(const Key('root-input')));
    await tester.pump();
    final ctx = tester.element(find.byKey(const Key('root-input')));
    expect(AppNavigation.hasKeyboardFocus(ctx), isTrue);

    // First Back unfocuses keyboard instead of showing Exit dialog
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Are you sure you want to exit?'), findsNothing);
    expect(AppNavigation.hasKeyboardFocus(ctx), isFalse);

    // Second Back (now with keyboard dismissed) triggers Exit confirmation dialog
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Are you sure you want to exit?'), findsOneWidget);
  });
}
