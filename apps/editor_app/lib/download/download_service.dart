import 'download_service_stub.dart'
    if (dart.library.html) 'download_service_web.dart'
    if (dart.library.io) 'download_service_mobile.dart';

class DownloadService {
  static Future<String?> downloadUrl(String url, String filename) {
    return getDownloadServiceImpl().downloadUrl(url, filename);
  }

  static Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) {
    return getDownloadServiceImpl().downloadTextFile(content, filename, mimeType: mimeType);
  }
}
