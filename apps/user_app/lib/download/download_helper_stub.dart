import 'download_types.dart';

void downloadUrlImpl(String url, String filename) {}

Future<DownloadProgressState> downloadUrlStreamImpl(
  String url,
  String filename, {
  required void Function(DownloadProgressState state) onProgress,
  DownloadHandle? handle,
}) async =>
    const DownloadProgressState(error: 'Downloads not supported on this platform.');

Future<bool> openDownloadedFileImpl(String? contentUri, String filename) async => false;
