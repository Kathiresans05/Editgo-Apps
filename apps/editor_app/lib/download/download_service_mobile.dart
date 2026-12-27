import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'download_service_stub.dart';

class MobileDownloadServiceImpl implements DownloadServiceImpl {
  @override
  Future<String?> downloadUrl(String url, String filename) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode != 200) {
        return null;
      }

      Directory? targetDir;
      if (Platform.isAndroid) {
        final publicDownload = Directory('/storage/emulated/0/Download');
        if (await publicDownload.exists()) {
          targetDir = publicDownload;
        }
      }
      
      targetDir ??= await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();

      final file = File('/');
      await file.writeAsBytes(response.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) async {
    try {
      Directory? targetDir;
      if (Platform.isAndroid) {
        final publicDownload = Directory('/storage/emulated/0/Download');
        if (await publicDownload.exists()) {
          targetDir = publicDownload;
        }
      }

      targetDir ??= await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();

      final file = File('/');
      await file.writeAsString(content, encoding: utf8);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}

DownloadServiceImpl getDownloadServiceImpl() => MobileDownloadServiceImpl();
