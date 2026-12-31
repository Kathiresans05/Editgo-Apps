import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppRouteObserver extends NavigatorObserver {
  final List<Route<dynamic>> _stack = <Route<dynamic>>[];

  List<Route<dynamic>> get stack => List.unmodifiable(_stack);

  String? get topRouteName => _stack.isNotEmpty ? _stack.last.settings.name : null;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    _stack.add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _stack.remove(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    _stack.remove(route);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    super.didReplace(newRoute: newRoute, oldRoute: oldRoute);
    if (oldRoute != null) {
      final idx = _stack.indexOf(oldRoute);
      if (idx != -1) {
        if (newRoute != null) {
          _stack[idx] = newRoute;
        } else {
          _stack.removeAt(idx);
        }
        return;
      }
    }
    if (newRoute != null) _stack.add(newRoute);
  }
}

class TabHistoryController {
  final int homeTab;
  final List<int> _history;

  TabHistoryController({this.homeTab = 0}) : _history = <int>[homeTab];

  int get current => _history.last;

  bool get canPop => _history.length > 1;

  List<int> get history => List.unmodifiable(_history);

  void pushTab(int tabIndex) {
    if (tabIndex == current) return;
    if (tabIndex == homeTab) {
      _history
        ..clear()
        ..add(homeTab);
      return;
    }
    _history.removeWhere((e) => e == tabIndex);
    _history.add(tabIndex);
  }

  int pop() {
    if (_history.length <= 1) return _history.first;
    _history.removeLast();
    return _history.last;
  }

  void resetToHome() {
    _history
      ..clear()
      ..add(homeTab);
  }
}

class AppNavigation {
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  static final AppRouteObserver routeObserver = AppRouteObserver();
  static bool _exitDialogOpen = false;

  static const PageTransitionsTheme pageTransitionsTheme = PageTransitionsTheme(
    builders: <TargetPlatform, PageTransitionsBuilder>{
      TargetPlatform.android: CupertinoPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
    },
  );

  static bool hasKeyboardFocus(BuildContext context) {
    if (MediaQuery.viewInsetsOf(context).bottom > 0) return true;
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode || !focus.hasFocus) return false;
    final ctx = focus.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  static bool dismissKeyboardIfOpen(BuildContext context) {
    if (hasKeyboardFocus(context)) {
      FocusManager.instance.primaryFocus?.unfocus();
      return true;
    }
    return false;
  }

  static Future<void> handleRootBack(
    BuildContext context, {
    bool Function()? tryPopNested,
    String appTitle = 'EditGo Admin',
  }) async {
    if (dismissKeyboardIfOpen(context)) {
      return;
    }
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      await nav.maybePop();
      return;
    }
    if (tryPopNested != null && tryPopNested()) {
      return;
    }
    await confirmAndExit(context, appTitle: appTitle);
  }

  static Future<void> confirmAndExit(
    BuildContext context, {
    String appTitle = 'EditGo Admin',
  }) async {
    if (_exitDialogOpen || !context.mounted) return;
    _exitDialogOpen = true;
    try {
      final shouldExit = await showDialog<bool>(
        context: context,
        barrierColor: Colors.black.withValues(alpha: 0.55),
        builder: (dlgCtx) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFFD1FAE5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.exit_to_app_rounded, color: Color(0xFF1B4D3E), size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Exit $appTitle?',
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: Color(0xFF111827)),
                ),
              ),
            ],
          ),
          content: const Text(
            'Are you sure you want to exit?',
            style: TextStyle(color: Color(0xFF4B5563), fontSize: 13.5, height: 1.35),
          ),
          actions: [
            OutlinedButton(
              onPressed: () => Navigator.of(dlgCtx).pop(false),
              child: const Text('Stay'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dlgCtx).pop(true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1B4D3E),
                foregroundColor: Colors.white,
              ),
              child: const Text('Exit App'),
            ),
          ],
        ),
      );
      if (shouldExit == true) {
        await SystemNavigator.pop();
      }
    } finally {
      _exitDialogOpen = false;
    }
  }
}

class EdgeSwipeBackScope extends StatefulWidget {
  final Widget child;
  final VoidCallback onSwipeBack;
  final bool enabled;

  const EdgeSwipeBackScope({
    super.key,
    required this.child,
    required this.onSwipeBack,
    this.enabled = true,
  });

  @override
  State<EdgeSwipeBackScope> createState() => _EdgeSwipeBackScopeState();
}

class _EdgeSwipeBackScopeState extends State<EdgeSwipeBackScope> {
  double _dragDistance = 0;
  bool _triggered = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: 24,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: (_) {
              _dragDistance = 0;
              _triggered = false;
            },
            onHorizontalDragUpdate: (details) {
              if (_triggered) return;
              if (details.delta.dx > 0) {
                _dragDistance += details.delta.dx;
              }
            },
            onHorizontalDragEnd: (details) {
              if (_triggered) return;
              final vx = details.primaryVelocity ?? 0;
              if (_dragDistance >= 48 || vx >= 320) {
                _triggered = true;
                widget.onSwipeBack();
              }
              _dragDistance = 0;
            },
          ),
        ),
      ],
    );
  }
}
