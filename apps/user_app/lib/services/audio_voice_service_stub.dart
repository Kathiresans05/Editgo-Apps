import 'dart:ui';

class AudioVoiceService {
  static Future<bool> startRecording() async => false;
  static Future<String?> stopAndUploadRecording() async => null;
  static void cancelRecording() {}
  static void speakOrPlay({required String text, String? audioUrl, VoidCallback? onEnded}) {}
  static void stop() {}
}
