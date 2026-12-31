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

class EditGoPartnerApp extends StatelessWidget {
  const EditGoPartnerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EditGo Partner',
      navigatorKey: AppNavigation.navigatorKey,
      navigatorObservers: [AppNavigation.routeObserver],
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
