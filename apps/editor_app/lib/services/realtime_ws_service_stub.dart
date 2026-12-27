import 'dart:async';
import 'package:flutter/foundation.dart';

class RealtimeWsService {
  final ValueNotifier<bool> isConnected = ValueNotifier<bool>(false);
  final StreamController<Map<String, dynamic>> _controller = StreamController.broadcast();

  RealtimeWsService({required String orderNumber, String role = 'EDITOR', String editorName = ''});

  Stream<Map<String, dynamic>> get events => _controller.stream;

  void connect() {}
  void send(Map<String, dynamic> payload) {}
  void dispose() {
    _controller.close();
    isConnected.dispose();
  }
}
