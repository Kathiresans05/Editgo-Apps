import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../config/api_config.dart';
import 'download_service_stub.dart';
import '../services/auth_http.dart';

class MobileDownloadServiceImpl implements DownloadServiceImpl {
  Future<Directory> _resolveDir() async {
    if (Platform.isAndroid) {
      final publicDownload = Directory('/storage/emulated/0/Download');
      if (await publicDownload.exists()) {
        return publicDownload;
      }
    }
    return await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  }

  String _safeFileName(String raw) {
    final base = raw.trim().split(RegExp(r'[/\\]')).last;
    return base.isEmpty ? 'editgo_${DateTime.now().millisecondsSinceEpoch}.mp4' : base;
  }

  @override
  Future<String?> downloadUrl(String url, String filename) async {
    try {
      final resolved = ApiConfig.resolveUrl(url);
      final response = await AuthHttp.get(Uri.parse(resolved));
      if (response.statusCode != 200) {
        return null;
      }
      final targetDir = await _resolveDir();
      final sep = Platform.pathSeparator;
      final file = File('${targetDir.path}$sep${_safeFileName(filename)}');
      await file.writeAsBytes(response.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) async {
    try {
      final targetDir = await _resolveDir();
      final sep = Platform.pathSeparator;
      final file = File('${targetDir.path}$sep${_safeFileName(filename)}');
      await file.writeAsString(content, encoding: utf8);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}

DownloadServiceImpl getDownloadServiceImpl() => MobileDownloadServiceImpl();
