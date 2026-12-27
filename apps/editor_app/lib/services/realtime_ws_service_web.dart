// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:html' as html;
import 'package:flutter/foundation.dart';
import '../config/api_config.dart';

class RealtimeWsService {
  final String orderNumber;
  final String role;
  final String editorName;
  final ValueNotifier<bool> isConnected = ValueNotifier<bool>(false);
  final StreamController<Map<String, dynamic>> _controller = StreamController.broadcast();

  html.WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  bool _disposed = false;

  RealtimeWsService({required this.orderNumber, this.role = 'EDITOR', this.editorName = ''});

  Stream<Map<String, dynamic>> get events => _controller.stream;

  void connect() {
    if (_disposed) return;
    _cleanupSocketOnly();

    final edParam = editorName.trim().isNotEmpty ? '&editorName=${Uri.encodeComponent(editorName.trim())}' : '';
    final uri = '${ApiConfig.wsBaseUrl}/ws/live?orderNumber=${Uri.encodeComponent(orderNumber)}&role=${Uri.encodeComponent(role)}$edParam';
    try {
      final ws = html.WebSocket(uri);
      _socket = ws;

      ws.onOpen.listen((_) {
        if (_disposed) return;
        isConnected.value = true;
        _heartbeatTimer?.cancel();
        _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
          send({'type': 'PING', 'orderNumber': orderNumber});
        });
      });

      ws.onMessage.listen((html.MessageEvent event) {
        if (_disposed) return;
        try {
          final raw = event.data?.toString() ?? '';
          if (raw.isEmpty) return;
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            _controller.add(Map<String, dynamic>.from(decoded));
          }
        } catch (_) {}
      });

      ws.onClose.listen((_) {
        if (_disposed) return;
        isConnected.value = false;
        _scheduleReconnect();
      });

      ws.onError.listen((_) {
        if (_disposed) return;
        isConnected.value = false;
        _scheduleReconnect();
      });
    } catch (_) {
      isConnected.value = false;
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _heartbeatTimer?.cancel();
    if (_disposed || (_reconnectTimer?.isActive ?? false)) return;
    _reconnectTimer = Timer(const Duration(seconds: 2), () {
      if (!_disposed) connect();
    });
  }

  void send(Map<String, dynamic> payload) {
    final ws = _socket;
    if (ws == null || ws.readyState != html.WebSocket.OPEN) return;
    try {
      ws.sendString(jsonEncode(payload));
    } catch (_) {}
  }

  void _cleanupSocketOnly() {
    _heartbeatTimer?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
  }

  void dispose() {
    _disposed = true;
    _reconnectTimer?.cancel();
    _cleanupSocketOnly();
    if (!_controller.isClosed) {
      _controller.close();
    }
    isConnected.dispose();
  }
}
