abstract class AdminSessionImpl {
  Future<void> write(String key, String value);
  Future<String?> read(String key);
  Future<void> clearAll();
}

class MemoryAdminSession implements AdminSessionImpl {
  static final Map<String, String> _mem = {};
  @override
  Future<void> write(String key, String value) async => _mem[key] = value;
  @override
  Future<String?> read(String key) async => _mem[key];
  @override
  Future<void> clearAll() async => _mem.clear();
}

AdminSessionImpl createAdminSession() => MemoryAdminSession();
