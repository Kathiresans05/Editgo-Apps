import 'dart:convert';
import 'package:flutter/material.dart';
import 'admin_auth_screen.dart';
import 'admin_dashboard_screen.dart';
import 'session/admin_session.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

void main() {
  runApp(const EditGoAdminApp());
}

class EditGoAdminApp extends StatefulWidget {
  const EditGoAdminApp({super.key});

  @override
  State<EditGoAdminApp> createState() => _EditGoAdminAppState();
}

class _EditGoAdminAppState extends State<EditGoAdminApp> {
  @override
  void initState() {
    super.initState();
    AuthHttp.onUnauthorized = _handleSessionExpired;
  }

  Future<void> _handleSessionExpired() async {
    try {
      await AdminSessionStorage.clearAll();
    } catch (_) {}
    final nav = AppNavigation.navigatorKey.currentState;
    if (nav == null) return;
    nav.pushAndRemoveUntil(
      MaterialPageRoute(
        settings: const RouteSettings(name: '/admin-auth'),
        builder: (_) => const AdminAuthScreen(),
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
      title: 'EditGo Admin Portal',
      navigatorKey: AppNavigation.navigatorKey,
      navigatorObservers: [AppNavigation.routeObserver],
      builder: (_, child) => _AdminOfflineOverlay(
        isOffline: AuthHttp.isOffline,
        child: child ?? const SizedBox.shrink(),
      ),
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1B4D3E)),
        pageTransitionsTheme: AppNavigation.pageTransitionsTheme,
        useMaterial3: true,
      ),
      home: const AdminAuthGate(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class _AdminOfflineOverlay extends StatelessWidget {
  final Widget child;
  final ValueNotifier<bool> isOffline;

  const _AdminOfflineOverlay({required this.child, required this.isOffline});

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

class AdminAuthGate extends StatefulWidget {
  const AdminAuthGate({super.key});

  @override
  State<AdminAuthGate> createState() => _AdminAuthGateState();
}

class _AdminAuthGateState extends State<AdminAuthGate> {
  @override
  void initState() {
    super.initState();
    _checkSession();
  }

  Future<void> _checkSession() async {
    final token = await AdminSessionStorage.read('jwt_token');
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AdminAuthScreen()),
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
        if ((me['role'] ?? '').toString() == 'ROLE_ADMIN') {
          final name = (me['name'] ?? 'Admin').toString();
          final email = (me['email'] ?? '').toString();
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => AdminDashboardScreen(token: token, adminName: name, adminEmail: email),
            ),
          );
          return;
        }
      }
      await AdminSessionStorage.clearAll();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const AdminAuthScreen()),
      );
    } catch (_) {
      final savedName = await AdminSessionStorage.read('admin_name');
      final savedEmail = await AdminSessionStorage.read('admin_email') ?? '';
      if (!mounted) return;
      if (savedName != null && savedName.isNotEmpty) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => AdminDashboardScreen(token: token, adminName: savedName, adminEmail: savedEmail),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const AdminAuthScreen()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFFF3F4F6),
      body: Center(
        child: CircularProgressIndicator(color: Color(0xFF1B4D3E)),
      ),
    );
  }
}
