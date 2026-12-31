import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'editor_auth_screen.dart';
import 'editor_dashboard_screen.dart';
import 'session/session_storage.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
  ));
  runApp(const EditGoPartnerApp());
}

class EditGoPartnerApp extends StatefulWidget {
  const EditGoPartnerApp({super.key});

  @override
  State<EditGoPartnerApp> createState() => _EditGoPartnerAppState();
}

class _EditGoPartnerAppState extends State<EditGoPartnerApp> {
  @override
  void initState() {
    super.initState();
    AuthHttp.onUnauthorized = _handleSessionExpired;
  }

  Future<void> _handleSessionExpired() async {
    try {
      await EditorSessionStorage.clearAll();
    } catch (_) {}
    final nav = AppNavigation.navigatorKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/editor-auth'),
        builder: (_) => const EditorAuthScreen(),
      ),
      (_) => false,
    );
    final ctx = AppNavigation.navigatorKey.currentContext;
    if (ctx != null && ctx.mounted) {
      ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFF991B1B),
          content: Text('Session expired. Please sign in again.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EditGo Partner',
      navigatorKey: AppNavigation.navigatorKey,
      navigatorObservers: [AppNavigation.routeObserver],
      builder: (_, child) => _PartnerOfflineOverlay(
        isOffline: AuthHttp.isOffline,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFEFE7DC),
        pageTransitionsTheme: AppNavigation.pageTransitionsTheme,
        appBarTheme: const AppBarTheme(
          systemOverlayStyle: SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
        ),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD95D24),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const EditorAuthGate(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class _PartnerOfflineOverlay extends StatelessWidget {
  final Widget child;
  final ValueNotifier<bool> isOffline;

  const _PartnerOfflineOverlay({required this.child, required this.isOffline});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: isOffline,
      builder: (_, offline, c) {
        if (!offline) return c!;
        return Stack(
          children: [
            c!,
            Positioned(
              left: 16,
              right: 16,
              top: 0,
              child: SafeArea(
                bottom: false,
                child: Material(
                  color: Colors.transparent,
                  child: Container(
                    margin: const EdgeInsets.only(top: 4),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: const Color(0xFF991B1B),
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 8, offset: Offset(0, 3))],
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.wifi_off_rounded, color: Colors.white, size: 15),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'No internet connection • Waiting to reconnect',
                            style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: child,
    );
  }
}

class EditorAuthGate extends StatefulWidget {
  const EditorAuthGate({super.key});

  @override
  State<EditorAuthGate> createState() => _EditorAuthGateState();
}

class _EditorAuthGateState extends State<EditorAuthGate> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    final token = await EditorSessionStorage.read('jwt_token');
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const EditorAuthScreen()),
      );
      return;
    }

    try {
      final res = await AuthHttp.get(
        Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 90));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final me = jsonDecode(res.body);
        final role = (me['role'] ?? '').toString();
        if (role != 'ROLE_EDITOR') {
          await EditorSessionStorage.clearAll();
          if (!mounted) return;
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const EditorAuthScreen()),
          );
          return;
        }
        final name = (me['name'] ?? '').toString();
        final email = (me['email'] ?? '').toString();
        await EditorSessionStorage.write('editor_name', name);
        await EditorSessionStorage.write('editor_email', email);
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => EditorDashboardScreen(editorName: name, editorEmail: email),
          ),
        );
      } else {
        await EditorSessionStorage.clearAll();
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const EditorAuthScreen()),
        );
      }
    } catch (_) {
      final savedName = await EditorSessionStorage.read('editor_name');
      final savedEmail = await EditorSessionStorage.read('editor_email') ?? '';
      if (!mounted) return;
      if (savedName != null && savedName.isNotEmpty) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => EditorDashboardScreen(editorName: savedName, editorEmail: savedEmail),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const EditorAuthScreen()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFFEFE7DC),
      body: Center(
        child: CircularProgressIndicator(color: Color(0xFFD95D24)),
      ),
    );
  }
}
