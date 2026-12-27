import 'download/download_service.dart';

class WebDownloadHelper {
  /// Universal downloader: works on Web (Desktop & Mobile Chrome) AND Native Mobile (Android / iOS)
  static Future<String?> downloadUrl(String url, String filename) {
    return DownloadService.downloadUrl(url, filename);
  }

  /// Universal text exporter: works on Web and Mobile
  static Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) {
    return DownloadService.downloadTextFile(content, filename, mimeType: mimeType);
  }
}
