import 'download_types.dart';

abstract class DownloadServiceImpl {
  Future<String?> downloadUrl(String url, String filename);
  Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'});

  Future<DownloadProgressState> downloadUrlStream(
    String url,
    String filename, {
    required void Function(DownloadProgressState state) onProgress,
    DownloadHandle? handle,
  });

  Future<bool> openDownloadedFile(String? contentUri, String filename) async => false;
}

DownloadServiceImpl getDownloadServiceImpl() => throw UnsupportedError('Platform not supported');
