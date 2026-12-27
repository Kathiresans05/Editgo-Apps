import 'session_storage_stub.dart';
import 'session_storage_io.dart'
    if (dart.library.html) 'session_storage_web.dart';

class EditorSessionStorage {
  static final SessionStorageImpl _impl = createSessionStorage();

  static Future<void> write(String key, String value) => _impl.write(key, value);
  static Future<String?> read(String key) => _impl.read(key);
  static Future<void> clearAll() => _impl.clearAll();
}
