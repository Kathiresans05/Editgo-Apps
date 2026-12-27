import 'package:flutter/material.dart';
import 'realtime_ws_service.dart';

class WebRtcLiveService {
  final ValueNotifier<bool> hasLocalStream = ValueNotifier<bool>(false);
  final ValueNotifier<bool> hasRemoteStream = ValueNotifier<bool>(false);
  final ValueNotifier<String> streamModeLabel = ValueNotifier<String>('');

  WebRtcLiveService({
    required String orderNumber,
    required String role,
    required RealtimeWsService wsService,
  });

  Future<bool> startBroadcast({bool screenShare = true}) async => false;
  void requestStreamIfActive() {}
  void handleSignal(Map<String, dynamic> msg) {}
  void stopBroadcast({bool notifyPeer = true}) {}

  Widget buildVideoView({double height = 220, bool isLocal = false}) {
    return SizedBox(
      height: height,
      child: const Center(
        child: Text(
          'Live video streaming is supported in Chrome / Web browsers.',
          style: TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ),
    );
  }

  void dispose() {
    hasLocalStream.dispose();
    hasRemoteStream.dispose();
    streamModeLabel.dispose();
  }
}
