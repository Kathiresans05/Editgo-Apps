import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import '../config/api_config.dart';
import '../services/auth_http.dart';

class AudioVoiceService {
  static final AudioRecorder _recorder = AudioRecorder();
  static AudioPlayer? _player;
  static StreamSubscription<void>? _completeSub;
  static String? _currentRecordingPath;

  static Future<bool> startRecording() async {
    try {
      cancelRecording();
      final allowed = await _recorder.hasPermission();
      if (!allowed) return false;

      final dir = await getTemporaryDirectory();
      final path = '${dir.path}${Platform.pathSeparator}voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      _currentRecordingPath = path;

      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, bitRate: 128000, sampleRate: 44100),
        path: path,
      );
      return true;
    } catch (_) {
      cancelRecording();
      return false;
    }
  }

  static Future<String?> stopAndUploadRecording() async {
    try {
      final stoppedPath = await _recorder.stop() ?? _currentRecordingPath;
      _currentRecordingPath = null;
      if (stoppedPath == null || stoppedPath.isEmpty) return null;

      final file = File(stoppedPath);
      if (!await file.exists()) return null;

      final bytes = await file.readAsBytes();
      try {
        await file.delete();
      } catch (_) {}

      if (bytes.isEmpty) return null;

      final fileName = 'voice_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${ApiConfig.baseUrl}/api/media/upload'),
      );
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
      final streamed = await AuthHttp.sendMultipart(request);
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final storedName = (data['storedName'] ?? '').toString();
        if (storedName.isNotEmpty) {
          return '${ApiConfig.baseUrl}/api/media/stream/$storedName';
        }
      }
      return null;
    } catch (_) {
      cancelRecording();
      return null;
    }
  }

  static void cancelRecording() {
    _currentRecordingPath = null;
    _recorder.cancel().catchError((_) {});
  }

  static void speakOrPlay({required String text, String? audioUrl, VoidCallback? onEnded}) {
    stop();
    final rawAudio = (audioUrl ?? '').trim();
    if (rawAudio.isEmpty) {
      onEnded?.call();
      return;
    }

    try {
      final resolved = ApiConfig.resolveStreamUrl(rawAudio);
      final player = AudioPlayer();
      _player = player;
      _completeSub = player.onPlayerComplete.listen((_) {
        onEnded?.call();
      });
      player.play(UrlSource(resolved)).catchError((_) {
        onEnded?.call();
      });
    } catch (_) {
      onEnded?.call();
    }
  }

  static void stop() {
    try {
      _completeSub?.cancel();
      _completeSub = null;
      _player?.stop();
      _player?.dispose();
      _player = null;
    } catch (_) {}
  }
}
