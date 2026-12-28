import 'dart:async';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../config/api_config.dart';
import '../services/auth_http.dart';
import 'download_types.dart';

const MethodChannel _mediaSaverChannel = MethodChannel('com.editgo/media_saver');

String _inferMimeType(String filename) {
  final lower = filename.toLowerCase();
  if (lower.endsWith('.mov')) return 'video/quicktime';
  if (lower.endsWith('.mkv')) return 'video/x-matroska';
  if (lower.endsWith('.webm')) return 'video/webm';
  if (lower.endsWith('.mp4')) return 'video/mp4';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.m4a') || lower.endsWith('.mp3')) return 'audio/mpeg';
  return 'video/mp4';
}

String _sanitizeFilename(String raw, String fallbackExt) {
  final base = raw.trim().split(RegExp(r'[/\\]')).last.split('?').first;
  if (base.isEmpty) {
    return 'EditGo_${DateTime.now().millisecondsSinceEpoch}$fallbackExt';
  }
  return base.replaceAll(RegExp(r'[<>:"|?*]'), '_');
}

Future<DownloadProgressState> downloadUrlStreamImpl(
  String url,
  String filename, {
  required void Function(DownloadProgressState state) onProgress,
  DownloadHandle? handle,
}) async {
  final client = http.Client();
  bool cancelled = false;
  File? tempFile;

  handle?.cancel = () {
    cancelled = true;
    try {
      client.close();
    } catch (_) {}
  };

  try {
    final resolved = ApiConfig.resolveUrl(url);
    final req = http.Request('GET', Uri.parse(resolved));
    req.headers.addAll(await AuthHttp.headers());

    onProgress(const DownloadProgressState());
    final streamed = await client.send(req).timeout(const Duration(seconds: 60));

    if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
      final errState = DownloadProgressState(
        error: 'Server returned status ${streamed.statusCode}. Please try again.',
      );
      onProgress(errState);
      return errState;
    }

    final totalBytes = streamed.contentLength ?? 0;
    final safeName = _sanitizeFilename(filename, '.mp4');
    final tempDir = await getTemporaryDirectory();
    tempFile = File(
      '${tempDir.path}${Platform.pathSeparator}dl_${DateTime.now().millisecondsSinceEpoch}_$safeName',
    );
    final sink = tempFile.openWrite();

    int received = 0;
    double smoothedSpeed = 0;
    DateTime lastTick = DateTime.now();
    int bytesSinceTick = 0;
    DateTime lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

    try {
      await for (final chunk in streamed.stream) {
        if (cancelled) {
          await sink.close();
          if (await tempFile.exists()) await tempFile.delete();
          const cState = DownloadProgressState(isCancelled: true);
          onProgress(cState);
          return cState;
        }
        sink.add(chunk);
        received += chunk.length;
        bytesSinceTick += chunk.length;

        final now = DateTime.now();
        final tickMs = now.difference(lastTick).inMilliseconds;
        if (tickMs >= 350) {
          final instantSpeed = (bytesSinceTick * 1000.0) / tickMs;
          smoothedSpeed = smoothedSpeed <= 0
              ? instantSpeed
              : (0.35 * instantSpeed + 0.65 * smoothedSpeed);
          lastTick = now;
          bytesSinceTick = 0;
        }

        if (now.difference(lastEmit).inMilliseconds >= 120) {
          lastEmit = now;
          onProgress(DownloadProgressState(
            receivedBytes: received,
            totalBytes: totalBytes,
            bytesPerSecond: smoothedSpeed,
          ));
        }
      }
      await sink.flush();
      await sink.close();
    } catch (e) {
      await sink.close();
      rethrow;
    }

    if (cancelled) {
      if (await tempFile.exists()) await tempFile.delete();
      const cState = DownloadProgressState(isCancelled: true);
      onProgress(cState);
      return cState;
    }

    final finalTotal = totalBytes > 0 ? totalBytes : received;
    onProgress(DownloadProgressState(
      receivedBytes: received,
      totalBytes: finalTotal,
      bytesPerSecond: smoothedSpeed,
      isSaving: true,
    ));

    String savedPath = '';
    String? contentUri;
    final mime = _inferMimeType(safeName);

    if (Platform.isAndroid) {
      try {
        final res = await _mediaSaverChannel.invokeMapMethod<String, dynamic>(
          'saveFileToDownloads',
          {
            'sourcePath': tempFile.path,
            'displayName': safeName,
            'mimeType': mime,
          },
        );
        if (res != null) {
          savedPath = (res['displayPath'] ?? '').toString();
          final uri = (res['contentUri'] ?? '').toString();
          if (uri.isNotEmpty) contentUri = uri;
        }
      } catch (_) {}
    }

    if (savedPath.isEmpty) {
      Directory? fallbackDir;
      if (Platform.isAndroid) {
        final extDirs = await getExternalStorageDirectories(type: StorageDirectory.downloads);
        if (extDirs != null && extDirs.isNotEmpty) {
          fallbackDir = extDirs.first;
        }
      }
      fallbackDir ??= await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      final dest = File('${fallbackDir.path}${Platform.pathSeparator}$safeName');
      await tempFile.copy(dest.path);
      savedPath = dest.path;
    }

    if (await tempFile.exists()) {
      try {
        await tempFile.delete();
      } catch (_) {}
    }

    final doneState = DownloadProgressState(
      receivedBytes: received,
      totalBytes: finalTotal,
      bytesPerSecond: smoothedSpeed,
      isDone: true,
      savedPath: savedPath,
      contentUri: contentUri,
    );
    onProgress(doneState);
    return doneState;
  } catch (e) {
    if (tempFile != null && await tempFile.exists()) {
      try {
        await tempFile.delete();
      } catch (_) {}
    }
    if (cancelled) {
      const cState = DownloadProgressState(isCancelled: true);
      onProgress(cState);
      return cState;
    }
    final errState = DownloadProgressState(
      error: 'Download interrupted. Check internet connection and retry.',
    );
    onProgress(errState);
    return errState;
  } finally {
    try {
      client.close();
    } catch (_) {}
  }
}

Future<bool> openDownloadedFileImpl(String? contentUri, String filename) async {
  if (!Platform.isAndroid || contentUri == null || contentUri.isEmpty) return false;
  try {
    final ok = await _mediaSaverChannel.invokeMethod<bool>('openDownloadsFile', {
      'contentUri': contentUri,
      'mimeType': _inferMimeType(filename),
    });
    return ok == true;
  } catch (_) {
    return false;
  }
}

void downloadUrlImpl(String url, String filename) {
  downloadUrlStreamImpl(url, filename, onProgress: (_) {});
}
