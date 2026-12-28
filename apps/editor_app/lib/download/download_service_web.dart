// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:convert';
import 'dart:html' as html;
import 'download_service_stub.dart';
import 'download_types.dart';

class WebDownloadServiceImpl extends DownloadServiceImpl {
  @override
  Future<String?> downloadUrl(String url, String filename) async {
    try {
      final anchor = html.AnchorElement(href: url)
        ..setAttribute('download', filename)
        ..target = '_blank';
      html.document.body?.append(anchor);
      anchor.click();
      anchor.remove();
      return 'Browser Downloads folder';
    } catch (_) {
      html.window.open(url, '_blank');
      return 'Browser Downloads folder';
    }
  }

  @override
  Future<DownloadProgressState> downloadUrlStream(
    String url,
    String filename, {
    required void Function(DownloadProgressState state) onProgress,
    DownloadHandle? handle,
  }) async {
    await downloadUrl(url, filename);
    const done = DownloadProgressState(
      isDone: true,
      savedPath: 'Browser Downloads folder',
    );
    onProgress(done);
    return done;
  }

  @override
  Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) async {
    try {
      final bytes = utf8.encode(content);
      final blob = html.Blob([bytes], mimeType);
      final url = html.Url.createObjectUrlFromBlob(blob);
      final anchor = html.AnchorElement(href: url)
        ..setAttribute('download', filename)
        ..target = '_blank';
      html.document.body?.append(anchor);
      anchor.click();
      anchor.remove();
      html.Url.revokeObjectUrl(url);
      return 'Downloads/';
    } catch (_) {
      return null;
    }
  }
}

DownloadServiceImpl getDownloadServiceImpl() => WebDownloadServiceImpl();
