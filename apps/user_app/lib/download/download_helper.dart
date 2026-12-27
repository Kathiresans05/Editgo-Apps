import 'download_helper_stub.dart'
    if (dart.library.html) 'download_helper_web.dart'
    if (dart.library.io) 'download_helper_io.dart';

class UserDownloadHelper {
  static void downloadUrl(String url, String filename) {
    downloadUrlImpl(url, filename);
  }
}
