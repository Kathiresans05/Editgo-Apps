// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'download_types.dart';

void downloadUrlImpl(String url, String filename) {
  try {
    final anchor = html.AnchorElement(href: url)
      ..setAttribute('download', filename)
      ..target = '_blank';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
  } catch (_) {
    html.window.open(url, '_blank');
  }
}

Future<DownloadProgressState> downloadUrlStreamImpl(
  String url,
  String filename, {
  required void Function(DownloadProgressState state) onProgress,
  DownloadHandle? handle,
}) async {
  downloadUrlImpl(url, filename);
  const done = DownloadProgressState(
    isDone: true,
    savedPath: 'Browser Downloads folder',
  );
  onProgress(done);
  return done;
}

Future<bool> openDownloadedFileImpl(String? contentUri, String filename) async => false;
