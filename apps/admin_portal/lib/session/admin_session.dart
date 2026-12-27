import 'admin_session_stub.dart';
import 'admin_session_stub.dart'
    if (dart.library.html) 'admin_session_web.dart' as impl;

class AdminSessionStorage {
  static final AdminSessionImpl _storage = impl.createAdminSession();

  static Future<void> write(String key, String value) => _storage.write(key, value);
  static Future<String?> read(String key) => _storage.read(key);
  static Future<void> clearAll() => _storage.clearAll();
}
