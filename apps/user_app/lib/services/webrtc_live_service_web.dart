// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'realtime_ws_service.dart';

class WebRtcLiveService {
  final String orderNumber;
  final String role;
  final RealtimeWsService wsService;

  final ValueNotifier<bool> hasLocalStream = ValueNotifier<bool>(false);
  final ValueNotifier<bool> hasRemoteStream = ValueNotifier<bool>(false);
  final ValueNotifier<String> streamModeLabel = ValueNotifier<String>('');

  static int _seq = 0;
  late final String _localViewType;
  late final String _remoteViewType;
  html.VideoElement? _localVideoEl;
  html.VideoElement? _remoteVideoEl;
  html.MediaStream? _localStream;
  html.MediaStream? _remoteStream;
  html.RtcPeerConnection? _pc;
  bool _remoteDescSet = false;
  final List<Map<String, dynamic>> _pendingIce = [];
  bool _disposed = false;

  WebRtcLiveService({
    required this.orderNumber,
    required this.role,
    required this.wsService,
  }) {
    _seq++;
    _localViewType = 'editgo-us-webrtc-local-$_seq';
    _remoteViewType = 'editgo-us-webrtc-remote-$_seq';

    ui_web.platformViewRegistry.registerViewFactory(_localViewType, (int _) {
      final v = html.VideoElement()
        ..autoplay = true
        ..muted = true
        ..setAttribute('playsinline', 'true')
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'contain'
        ..style.backgroundColor = '#120C10'
        ..style.borderRadius = '12px';
      _localVideoEl = v;
      if (_localStream != null) {
        v.srcObject = _localStream;
        v.play().catchError((_) {});
      }
      return v;
    });

    ui_web.platformViewRegistry.registerViewFactory(_remoteViewType, (int _) {
      final v = html.VideoElement()
        ..autoplay = true
        ..controls = true
        ..setAttribute('playsinline', 'true')
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.objectFit = 'contain'
        ..style.backgroundColor = '#120C10'
        ..style.borderRadius = '12px';
      _remoteVideoEl = v;
      if (_remoteStream != null) {
        v.srcObject = _remoteStream;
        v.play().catchError((_) {});
      }
      return v;
    });
  }

  Future<bool> startBroadcast({bool screenShare = true}) async {
    if (_disposed) return false;
    stopBroadcast(notifyPeer: false);

    try {
      final mediaDevices = html.window.navigator.mediaDevices;
      if (mediaDevices == null) return false;

      html.MediaStream? stream;
      if (screenShare) {
        final nav = globalContext.getProperty<JSObject?>('navigator'.toJS);
        final jsDevices = nav?.getProperty<JSObject?>('mediaDevices'.toJS);
        if (jsDevices == null) return false;
        try {
          final promise = jsDevices.callMethod<JSPromise<JSAny?>>(
            'getDisplayMedia'.toJS,
            {'video': true, 'audio': true}.jsify(),
          );
          final raw = await promise.toDart;
          stream = raw as html.MediaStream?;
        } catch (_) {
          final promise = jsDevices.callMethod<JSPromise<JSAny?>>(
            'getDisplayMedia'.toJS,
            {'video': true}.jsify(),
          );
          final raw = await promise.toDart;
          stream = raw as html.MediaStream?;
        }
      } else {
        stream = await mediaDevices.getUserMedia({'video': true, 'audio': true});
      }

      if (stream == null || _disposed) return false;
      _localStream = stream;
      if (_localVideoEl != null) {
        _localVideoEl!.srcObject = stream;
        _localVideoEl!.play().catchError((_) {});
      }

      for (final track in stream.getVideoTracks()) {
        track.onEnded.listen((_) {
          if (!_disposed) stopBroadcast();
        });
      }

      streamModeLabel.value = screenShare ? 'Screen Share Live' : 'Camera + Mic Live';
      hasLocalStream.value = true;

      await _sendOffer();
      return true;
    } catch (_) {
      stopBroadcast(notifyPeer: false);
      return false;
    }
  }

  void requestStreamIfActive() {
    if (_disposed) return;
    wsService.send({
      'type': 'WEBRTC_READY',
      'orderNumber': orderNumber,
      'senderRole': role,
    });
  }

  html.RtcPeerConnection _createPeerConnection() {
    _closePeerOnly();
    final pc = html.RtcPeerConnection({
      'iceServers': [
        {'urls': 'stun:stun.l.google.com:19302'},
        {'urls': 'stun:stun1.l.google.com:19302'},
      ],
    });

    pc.onIceCandidate.listen((event) {
      final cand = event.candidate;
      if (cand != null && !_disposed) {
        wsService.send({
          'type': 'WEBRTC_ICE',
          'orderNumber': orderNumber,
          'senderRole': role,
          'candidate': cand.candidate,
          'sdpMid': cand.sdpMid,
          'sdpMLineIndex': cand.sdpMLineIndex,
        });
      }
    });

    pc.onTrack.listen((event) {
      if (_disposed) return;
      final streams = event.streams;
      if (streams != null && streams.isNotEmpty) {
        final remote = streams.first;
        _remoteStream = remote;
        if (_remoteVideoEl != null) {
          _remoteVideoEl!.srcObject = remote;
          _remoteVideoEl!.play().catchError((_) {});
        }
        hasRemoteStream.value = true;
      }
    });

    _pc = pc;
    return pc;
  }

  Future<void> _sendOffer() async {
    if (_localStream == null || _disposed) return;
    final pc = _createPeerConnection();
    for (final track in _localStream!.getTracks()) {
      pc.addTrack(track, _localStream!);
    }
    final offer = await pc.createOffer();
    await pc.setLocalDescription({'type': offer.type, 'sdp': offer.sdp});

    wsService.send({
      'type': 'WEBRTC_OFFER',
      'orderNumber': orderNumber,
      'senderRole': role,
      'sdp': offer.sdp,
      'sdpType': offer.type ?? 'offer',
      'modeLabel': streamModeLabel.value,
    });
  }

  Future<void> handleSignal(Map<String, dynamic> msg) async {
    if (_disposed) return;
    final type = (msg['type'] ?? '').toString();
    final senderRole = (msg['senderRole'] ?? '').toString();
    if (senderRole == role) return;

    try {
      if (type == 'WEBRTC_READY') {
        if (hasLocalStream.value && _localStream != null) {
          await _sendOffer();
        }
      } else if (type == 'WEBRTC_OFFER') {
        final pc = _createPeerConnection();
        final sdp = (msg['sdp'] ?? '').toString();
        final sdpType = (msg['sdpType'] ?? 'offer').toString();
        final modeLabel = (msg['modeLabel'] ?? 'Live Stream').toString();
        if (modeLabel.isNotEmpty) {
          streamModeLabel.value = modeLabel;
        }
        await pc.setRemoteDescription({'type': sdpType, 'sdp': sdp});
        _remoteDescSet = true;
        await _flushPendingIce();

        final answer = await pc.createAnswer();
        await pc.setLocalDescription({'type': answer.type, 'sdp': answer.sdp});

        wsService.send({
          'type': 'WEBRTC_ANSWER',
          'orderNumber': orderNumber,
          'senderRole': role,
          'sdp': answer.sdp,
          'sdpType': answer.type ?? 'answer',
        });
      } else if (type == 'WEBRTC_ANSWER' && _pc != null) {
        final sdp = (msg['sdp'] ?? '').toString();
        final sdpType = (msg['sdpType'] ?? 'answer').toString();
        await _pc!.setRemoteDescription({'type': sdpType, 'sdp': sdp});
        _remoteDescSet = true;
        await _flushPendingIce();
      } else if (type == 'WEBRTC_ICE') {
        if (_pc != null && _remoteDescSet) {
          await _addIce(msg);
        } else {
          _pendingIce.add(msg);
        }
      } else if (type == 'WEBRTC_END') {
        _closePeerOnly();
        try {
          _remoteStream?.getTracks().forEach((t) => t.stop());
        } catch (_) {}
        _remoteStream = null;
        if (_remoteVideoEl != null) {
          _remoteVideoEl!.pause();
          _remoteVideoEl!.srcObject = null;
        }
        hasRemoteStream.value = false;
      }
    } catch (_) {}
  }

  Future<void> _flushPendingIce() async {
    if (_pc == null || !_remoteDescSet) return;
    final copy = List<Map<String, dynamic>>.from(_pendingIce);
    _pendingIce.clear();
    for (final ice in copy) {
      await _addIce(ice);
    }
  }

  Future<void> _addIce(Map<String, dynamic> ice) async {
    if (_pc == null) return;
    try {
      await _pc!.addIceCandidate({
        'candidate': ice['candidate'],
        'sdpMid': ice['sdpMid'],
        'sdpMLineIndex': ice['sdpMLineIndex'],
      });
    } catch (_) {}
  }

  void stopBroadcast({bool notifyPeer = true}) {
    if (notifyPeer) {
      wsService.send({
        'type': 'WEBRTC_END',
        'orderNumber': orderNumber,
        'senderRole': role,
      });
    }
    try {
      _localStream?.getTracks().forEach((t) => t.stop());
    } catch (_) {}
    _localStream = null;
    if (_localVideoEl != null) {
      _localVideoEl!.srcObject = null;
    }
    hasLocalStream.value = false;
    streamModeLabel.value = '';
    _closePeerOnly();
  }

  void _closePeerOnly() {
    _remoteDescSet = false;
    _pendingIce.clear();
    try {
      _pc?.close();
    } catch (_) {}
    _pc = null;
  }

  Widget buildVideoView({double height = 220, bool isLocal = false}) {
    return SizedBox(
      width: double.infinity,
      height: height,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: HtmlElementView(viewType: isLocal ? _localViewType : _remoteViewType),
      ),
    );
  }

  void dispose() {
    _disposed = true;
    stopBroadcast(notifyPeer: false);
    try {
      _remoteStream?.getTracks().forEach((t) => t.stop());
    } catch (_) {}
    _remoteStream = null;
    if (_remoteVideoEl != null) {
      try {
        _remoteVideoEl!.pause();
        _remoteVideoEl!.srcObject = null;
        _remoteVideoEl!.remove();
      } catch (_) {}
      _remoteVideoEl = null;
    }
    if (_localVideoEl != null) {
      try {
        _localVideoEl!.pause();
        _localVideoEl!.srcObject = null;
        _localVideoEl!.remove();
      } catch (_) {}
      _localVideoEl = null;
    }
    hasLocalStream.dispose();
    hasRemoteStream.dispose();
    streamModeLabel.dispose();
  }
}
