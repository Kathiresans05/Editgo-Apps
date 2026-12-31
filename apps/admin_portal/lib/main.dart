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

class EditGoAdminApp extends StatelessWidget {
  const EditGoAdminApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EditGo Admin Portal',
      navigatorKey: AppNavigation.navigatorKey,
      navigatorObservers: [AppNavigation.routeObserver],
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
