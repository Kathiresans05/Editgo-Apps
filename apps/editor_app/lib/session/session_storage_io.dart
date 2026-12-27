import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'session_storage_stub.dart';

class IoSessionStorage implements SessionStorageImpl {
  Future<File> _sessionFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/editgo_editor_session.json');
  }

  Future<Map<String, String>> _readMap() async {
    try {
      final f = await _sessionFile();
      if (!await f.exists()) return {};
      final raw = await f.readAsString();
      if (raw.trim().isEmpty) return {};
      final Map<String, dynamic> decoded = jsonDecode(raw);
      return decoded.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> write(String key, String value) async {
    final map = await _readMap();
    map[key] = value;
    final f = await _sessionFile();
    await f.writeAsString(jsonEncode(map));
  }

  @override
  Future<String?> read(String key) async {
    final map = await _readMap();
    return map[key];
  }

  @override
  Future<void> clearAll() async {
    try {
      final f = await _sessionFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

SessionStorageImpl createSessionStorage() => IoSessionStorage();
