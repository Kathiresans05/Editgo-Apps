// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'session_storage_stub.dart';

class WebSessionStorage implements SessionStorageImpl {
  @override
  Future<void> write(String key, String value) async {
    html.window.localStorage['editgo_editor_$key'] = value;
  }

  @override
  Future<String?> read(String key) async {
    return html.window.localStorage['editgo_editor_$key'];
  }

  @override
  Future<void> clearAll() async {
    final keys = html.window.localStorage.keys.where((k) => k.startsWith('editgo_editor_')).toList();
    for (final k in keys) {
      html.window.localStorage.remove(k);
    }
  }
}

SessionStorageImpl createSessionStorage() => WebSessionStorage();
