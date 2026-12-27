// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:typed_data';
import 'dart:ui';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import '../services/auth_http.dart';

class AudioVoiceService {
  static html.AudioElement? _currentAudio;
  static html.MediaStream? _activeStream;
  static html.MediaRecorder? _recorder;
  static final List<html.Blob> _chunks = [];
  static String _mimeType = 'audio/webm';
  static Completer<void>? _stopCompleter;

  static Future<bool> startRecording() async {
    try {
      cancelRecording();
      final devices = html.window.navigator.mediaDevices;
      if (devices == null) return false;

      _activeStream = await devices.getUserMedia({'audio': true});
      _chunks.clear();

      if (html.MediaRecorder.isTypeSupported('audio/webm;codecs=opus')) {
        _mimeType = 'audio/webm;codecs=opus';
      } else if (html.MediaRecorder.isTypeSupported('audio/webm')) {
        _mimeType = 'audio/webm';
      } else if (html.MediaRecorder.isTypeSupported('audio/ogg')) {
        _mimeType = 'audio/ogg';
      } else {
        _mimeType = '';
      }

      _recorder = _mimeType.isNotEmpty
          ? html.MediaRecorder(_activeStream!, {'mimeType': _mimeType})
          : html.MediaRecorder(_activeStream!);

      _recorder!.addEventListener('dataavailable', (html.Event event) {
        final blobEvent = event as html.BlobEvent;
        final blob = blobEvent.data;
        if (blob != null && blob.size > 0) {
          _chunks.add(blob);
        }
      });

      _stopCompleter = Completer<void>();
      _recorder!.addEventListener('stop', (html.Event _) {
        if (_stopCompleter != null && !_stopCompleter!.isCompleted) {
          _stopCompleter!.complete();
        }
      });

      _recorder!.start(250);
      return true;
    } catch (_) {
      cancelRecording();
      return false;
    }
  }

  static Future<String?> stopAndUploadRecording() async {
    try {
      final recorder = _recorder;
      if (recorder == null) return null;

      if (recorder.state == 'recording') {
        recorder.stop();
        await (_stopCompleter?.future ?? Future.value()).timeout(
          const Duration(seconds: 3),
          onTimeout: () {},
        );
      }

      _stopMicTracks();

      if (_chunks.isEmpty) return null;
      final effectiveMime = _mimeType.contains('ogg') ? 'audio/ogg' : 'audio/webm';
      final ext = effectiveMime.contains('ogg') ? 'ogg' : 'webm';
      final blob = html.Blob(_chunks, effectiveMime);
      _chunks.clear();
      _recorder = null;

      final readerCompleter = Completer<Uint8List?>();
      final reader = html.FileReader();
      reader.onLoadEnd.listen((_) {
        final res = reader.result;
        if (!readerCompleter.isCompleted) {
          readerCompleter.complete(res is Uint8List ? res : null);
        }
      });
      reader.readAsArrayBuffer(blob);

      final bytes = await readerCompleter.future;
      if (bytes == null || bytes.isEmpty) return null;

      final fileName = 'voice_${DateTime.now().millisecondsSinceEpoch}.$ext';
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
    try {
      if (_recorder != null && _recorder!.state == 'recording') {
        _recorder!.stop();
      }
    } catch (_) {}
    _stopMicTracks();
    _chunks.clear();
    _recorder = null;
    _stopCompleter = null;
  }

  static void _stopMicTracks() {
    try {
      _activeStream?.getTracks().forEach((track) => track.stop());
    } catch (_) {}
    _activeStream = null;
  }

  static void speakOrPlay({required String text, String? audioUrl, VoidCallback? onEnded}) {
    stop();
    try {
      final rawAudio = (audioUrl ?? '').trim();
      if (rawAudio.isNotEmpty) {
        final baseResolved = rawAudio.startsWith('http') ? rawAudio : '${ApiConfig.baseUrl}$rawAudio';
        final streamUrl = baseResolved.replaceFirst('/api/media/download/', '/api/media/stream/');
        _currentAudio = html.AudioElement(streamUrl)..preload = 'auto';
        _currentAudio!.onEnded.listen((_) => onEnded?.call());
        _currentAudio!.onError.listen((_) => onEnded?.call());
        _currentAudio!.play();
        return;
      }

      if (html.window.speechSynthesis != null && text.trim().isNotEmpty) {
        final utterance = html.SpeechSynthesisUtterance(text);
        utterance.rate = 1.0;
        utterance.pitch = 1.0;
        utterance.volume = 1.0;
        html.window.speechSynthesis!.speak(utterance);
      }
    } catch (_) {
      onEnded?.call();
    }
  }

  static void stop() {
    try {
      if (html.window.speechSynthesis != null) {
        html.window.speechSynthesis!.cancel();
      }
      if (_currentAudio != null) {
        _currentAudio!.pause();
        _currentAudio = null;
      }
    } catch (_) {}
  }
}
