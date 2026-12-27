import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'session/session_storage.dart';
import 'editor_dashboard_screen.dart';
import 'config/api_config.dart';

class EditorAuthScreen extends StatefulWidget {
  const EditorAuthScreen({super.key});

  @override
  State<EditorAuthScreen> createState() => _EditorAuthScreenState();
}

class _EditorAuthScreenState extends State<EditorAuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _specialtyCtrl = TextEditingController(text: 'Fast Hooks & Viral Reels');
  final _softwareCtrl = TextEditingController(text: 'Premiere Pro, CapCut, After Effects');
  final _languagesCtrl = TextEditingController(text: 'Tamil, English');
  final _experienceCtrl = TextEditingController(text: '3 yrs exp');

  bool _isLogin = true;
  bool _isSubmitting = false;
  bool _obscure = true;
  String? _errorText;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _specialtyCtrl.dispose();
    _softwareCtrl.dispose();
    _languagesCtrl.dispose();
    _experienceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });

    final endpoint = _isLogin ? 'login' : 'register';
    final payload = _isLogin
        ? {
            'email': _emailCtrl.text.trim(),
            'password': _passwordCtrl.text,
          }
        : {
            'name': _nameCtrl.text.trim(),
            'email': _emailCtrl.text.trim(),
            'password': _passwordCtrl.text,
            'role': 'ROLE_EDITOR',
            'specialty': _specialtyCtrl.text.trim(),
            'software': _softwareCtrl.text.trim(),
            'languages': _languagesCtrl.text.trim(),
            'experience': _experienceCtrl.text.trim(),
            'speed': '20-25 mins delivery',
          };

    try {
      final res = await http
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/auth/$endpoint'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 8));

      final body = jsonDecode(res.body);
      if (res.statusCode == 200 && body['token'] != null) {
        final role = (body['role'] ?? '').toString();
        if (role != 'ROLE_EDITOR') {
          if (mounted) {
            setState(() {
              _isSubmitting = false;
              _errorText = 'This email is a Client account. Please sign in with an Editor Partner account or create one.';
            });
          }
          return;
        }

        final editorName = (body['name'] ?? '').toString();
        final editorEmail = (body['email'] ?? _emailCtrl.text.trim()).toString();
        await EditorSessionStorage.write('jwt_token', body['token'].toString());
        await EditorSessionStorage.write('editor_name', editorName);
        await EditorSessionStorage.write('editor_email', editorEmail);
        await EditorSessionStorage.write('editor_role', role);

        if (!mounted) return;
        Navigator.of(context).pushAndRemoveUntil(
          MaterialPageRoute(
            builder: (_) => EditorDashboardScreen(
              editorName: editorName,
              editorEmail: editorEmail,
            ),
          ),
          (_) => false,
        );
      } else {
        if (mounted) {
          setState(() {
            _isSubmitting = false;
            _errorText = (body['message'] ?? 'Login failed (${res.statusCode})').toString();
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
          _errorText = 'Cannot reach backend server (http://localhost:8080).';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F1EC),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF9),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFE7DFD8)),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF881337).withValues(alpha: 0.08),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Color(0xFF5B122F), Color(0xFF881337)],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.movie_filter_rounded, color: Color(0xFFFFFDF9), size: 26),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'EditGo Partner Studio',
                                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Color(0xFF1F1619)),
                                ),
                                Text(
                                  'Real-Time Creator & Editor Portal',
                                  style: TextStyle(fontSize: 12, color: Color(0xFF5C4D52)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6F1EC),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _isLogin = true;
                                  _errorText = null;
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: _isLogin ? const Color(0xFF881337) : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    'Editor Sign In',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: _isLogin ? const Color(0xFFFFFDF9) : const Color(0xFF5C4D52),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: GestureDetector(
                                onTap: () => setState(() {
                                  _isLogin = false;
                                  _errorText = null;
                                }),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 10),
                                  decoration: BoxDecoration(
                                    color: !_isLogin ? const Color(0xFF881337) : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    'Join as Editor',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: !_isLogin ? const Color(0xFFFFFDF9) : const Color(0xFF5C4D52),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (!_isLogin) ...[
                        _buildInput(_nameCtrl, 'Editor Full Name', Icons.person_outline_rounded,
                            validator: (v) => (v == null || v.trim().length < 2) ? 'Enter editor name' : null),
                        const SizedBox(height: 12),
                      ],
                      _buildInput(_emailCtrl, 'Editor Email', Icons.email_outlined,
                          keyboardType: TextInputType.emailAddress,
                          validator: (v) => (v == null || !v.contains('@')) ? 'Enter a valid email' : null),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: _obscure,
                        style: const TextStyle(color: Color(0xFF1F1619), fontSize: 14),
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline_rounded, color: Color(0xFF881337)),
                          suffixIcon: IconButton(
                            icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility, color: const Color(0xFF5C4D52)),
                            onPressed: () => setState(() => _obscure = !_obscure),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF6F1EC),
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF881337), width: 1.5)),
                        ),
                        validator: (v) => (v == null || v.length < 6) ? 'Minimum 6 characters' : null,
                      ),
                      if (!_isLogin) ...[
                        const SizedBox(height: 12),
                        _buildInput(_specialtyCtrl, 'Specialty (e.g. Fast Hooks & Reels)', Icons.movie_creation_outlined),
                        const SizedBox(height: 12),
                        _buildInput(_softwareCtrl, 'Editing Tools (comma separated)', Icons.build_outlined),
                        const SizedBox(height: 12),
                        _buildInput(_languagesCtrl, 'Languages (e.g. Tamil, English)', Icons.translate_rounded),
                      ],
                      if (_errorText != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFFCA5A5)),
                          ),
                          child: Text(
                            _errorText!,
                            style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                      const SizedBox(height: 18),
                      ElevatedButton(
                        onPressed: _isSubmitting ? null : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF881337),
                          foregroundColor: const Color(0xFFFFFDF9),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        child: _isSubmitting
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(color: Color(0xFFFFFDF9), strokeWidth: 2),
                              )
                            : Text(
                                _isLogin ? 'Open Editor Studio' : 'Register & Open Studio',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInput(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return TextFormField(
      controller: ctrl,
      keyboardType: keyboardType,
      validator: validator,
      style: const TextStyle(color: Color(0xFF1F1619), fontSize: 14),
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: const Color(0xFF881337)),
        filled: true,
        fillColor: const Color(0xFFF6F1EC),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF881337), width: 1.5)),
      ),
    );
  }
}
