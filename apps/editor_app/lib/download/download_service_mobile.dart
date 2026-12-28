import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../config/api_config.dart';
import '../services/auth_http.dart';
import 'download_service_stub.dart';
import 'download_types.dart';

const MethodChannel _mediaSaverChannel = MethodChannel('com.editgo/media_saver');

class MobileDownloadServiceImpl extends DownloadServiceImpl {
  Future<Directory> _resolveFallbackDir() async {
    if (Platform.isAndroid) {
      final extDirs = await getExternalStorageDirectories(type: StorageDirectory.downloads);
      if (extDirs != null && extDirs.isNotEmpty) {
        return extDirs.first;
      }
    }
    return await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  }

  String _safeFileName(String raw, {String fallbackExt = '.mp4'}) {
    final base = raw.trim().split(RegExp(r'[/\\]')).last.split('?').first;
    if (base.isEmpty) {
      return 'EditGo_${DateTime.now().millisecondsSinceEpoch}$fallbackExt';
    }
    return base.replaceAll(RegExp(r'[<>:"|?*]'), '_');
  }

  String _inferMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.mkv')) return 'video/x-matroska';
    if (lower.endsWith('.webm')) return 'video/webm';
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.txt')) return 'text/plain';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    return 'video/mp4';
  }

  Future<Map<String, String>> _persistToDownloads(File sourceFile, String safeName, String mimeType) async {
    if (Platform.isAndroid) {
      try {
        final res = await _mediaSaverChannel.invokeMapMethod<String, dynamic>(
          'saveFileToDownloads',
          {
            'sourcePath': sourceFile.path,
            'displayName': safeName,
            'mimeType': mimeType,
          },
        );
        if (res != null && (res['displayPath'] ?? '').toString().isNotEmpty) {
          return {
            'displayPath': res['displayPath'].toString(),
            'contentUri': (res['contentUri'] ?? '').toString(),
          };
        }
      } catch (_) {}
    }

    final targetDir = await _resolveFallbackDir();
    final sep = Platform.pathSeparator;
    final file = File('${targetDir.path}$sep$safeName');
    await sourceFile.copy(file.path);
    return {'displayPath': file.path, 'contentUri': ''};
  }

  @override
  Future<DownloadProgressState> downloadUrlStream(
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
        final err = DownloadProgressState(
          error: 'Server returned status ${streamed.statusCode}. Please try again.',
        );
        onProgress(err);
        return err;
      }

      final totalBytes = streamed.contentLength ?? 0;
      final safeName = _safeFileName(filename);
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
      } catch (_) {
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

      final saved = await _persistToDownloads(tempFile, safeName, _inferMimeType(safeName));
      if (await tempFile.exists()) {
        try {
          await tempFile.delete();
        } catch (_) {}
      }

      final done = DownloadProgressState(
        receivedBytes: received,
        totalBytes: finalTotal,
        bytesPerSecond: smoothedSpeed,
        isDone: true,
        savedPath: saved['displayPath'],
        contentUri: saved['contentUri'],
      );
      onProgress(done);
      return done;
    } catch (_) {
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
      final err = DownloadProgressState(
        error: 'Download interrupted. Check internet connection and retry.',
      );
      onProgress(err);
      return err;
    } finally {
      try {
        client.close();
      } catch (_) {}
    }
  }

  @override
  Future<bool> openDownloadedFile(String? contentUri, String filename) async {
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

  @override
  Future<String?> downloadUrl(String url, String filename) async {
    final res = await downloadUrlStream(url, filename, onProgress: (_) {});
    return res.isDone ? res.savedPath : null;
  }

  @override
  Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) async {
    try {
      final safeName = _safeFileName(filename, fallbackExt: '.txt');
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}${Platform.pathSeparator}$safeName');
      await tempFile.writeAsString(content, encoding: utf8);
      final saved = await _persistToDownloads(tempFile, safeName, mimeType);
      try {
        await tempFile.delete();
      } catch (_) {}
      return saved['displayPath'];
    } catch (_) {
      return null;
    }
  }
}

DownloadServiceImpl getDownloadServiceImpl() => MobileDownloadServiceImpl();
