abstract class DownloadServiceImpl {
  Future<String?> downloadUrl(String url, String filename);
  Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'});
}

DownloadServiceImpl getDownloadServiceImpl() => throw UnsupportedError('Platform not supported');
