import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/foundation.dart';
import '../config/api_config.dart';

class RealtimeWsService {
  final String orderNumber;
  final String role;
  final String editorName;
  final ValueNotifier<bool> isConnected = ValueNotifier<bool>(false);
  final StreamController<Map<String, dynamic>> _controller = StreamController.broadcast();

  io.WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _heartbeatTimer;
  bool _disposed = false;

  RealtimeWsService({required this.orderNumber, this.role = 'EDITOR', this.editorName = ''});

  Stream<Map<String, dynamic>> get events => _controller.stream;

  Future<void> connect() async {
    if (_disposed) return;
    _cleanupSocketOnly();
    final edParam = editorName.trim().isNotEmpty ? '&editorName=${Uri.encodeComponent(editorName.trim())}' : '';
    final uri = '${ApiConfig.wsBaseUrl}/ws/live?orderNumber=${Uri.encodeComponent(orderNumber)}&role=${Uri.encodeComponent(role)}$edParam';
    try {
      final ws = await io.WebSocket.connect(uri);
      if (_disposed) {
        await ws.close();
        return;
      }
      _socket = ws;
      isConnected.value = true;

      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        send({'type': 'PING', 'orderNumber': orderNumber});
      });

      ws.listen(
        (raw) {
          if (_disposed) return;
          try {
            final decoded = jsonDecode(raw.toString());
            if (decoded is Map) {
              _controller.add(Map<String, dynamic>.from(decoded));
            }
          } catch (_) {}
        },
        onDone: () {
          if (_disposed) return;
          isConnected.value = false;
          _scheduleReconnect();
        },
        onError: (_) {
          if (_disposed) return;
          isConnected.value = false;
          _scheduleReconnect();
        },
      );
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
    if (ws == null) return;
    try {
      ws.add(jsonEncode(payload));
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
