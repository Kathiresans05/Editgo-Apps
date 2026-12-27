// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'admin_session_stub.dart';

class WebAdminSession implements AdminSessionImpl {
  @override
  Future<void> write(String key, String value) async {
    html.window.localStorage['editgo_admin_$key'] = value;
  }

  @override
  Future<String?> read(String key) async {
    return html.window.localStorage['editgo_admin_$key'];
  }

  @override
  Future<void> clearAll() async {
    final keys = html.window.localStorage.keys.where((k) => k.startsWith('editgo_admin_')).toList();
    for (final k in keys) {
      html.window.localStorage.remove(k);
    }
  }
}

AdminSessionImpl createAdminSession() => WebAdminSession();
