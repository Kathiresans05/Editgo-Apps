import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'services/audio_voice_service.dart';
import 'services/realtime_ws_service.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class OrderChatScreen extends StatefulWidget {
  final String orderNumber;
  final String editorName;

  const OrderChatScreen({
    super.key,
    required this.orderNumber,
    required this.editorName,
  });

  @override
  State<OrderChatScreen> createState() => _OrderChatScreenState();
}

class _OrderChatScreenState extends State<OrderChatScreen> {
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  bool _isRecordingVoice = false;
  bool _isUploadingVoice = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  Timer? _pollTimer;
  Timer? _typingHideTimer;
  Timer? _typingThrottle;
  bool _peerTyping = false;
  String? _playingVoiceMsgKey;
  late final RealtimeWsService _wsService;
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  final List<String> _cannedSnippets = [
    '🎬 Raw footage received, starting edit now!',
    '⏱️ First draft uploaded! Please check it.',
    '🔊 Audio leveled & BGM balanced cleanly.',
    '🎨 Color grading & transitions applied.',
    '🚀 Revisions done! Uploading updated cut.',
    '✅ Ready for final review & approval!',
  ];

  @override
  void initState() {
    super.initState();
    _wsService = RealtimeWsService(orderNumber: widget.orderNumber, role: 'EDITOR');
    _wsSub = _wsService.events.listen(_handleWsEvent);
    _wsService.connect();

    _fetchMessages(scroll: true);
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) _fetchMessages(scroll: false);
    });
  }

  void _handleWsEvent(Map<String, dynamic> ev) {
    if (!mounted) return;
    final type = (ev['type'] ?? '').toString();
    if (type == 'CHAT_MESSAGE' && ev['message'] is Map) {
      final incoming = Map<String, dynamic>.from(ev['message']);
      final incomingId = incoming['id']?.toString();
      setState(() {
        _peerTyping = false;
        _messages.removeWhere((m) {
          final idStr = (m['id'] ?? '').toString();
          return idStr.startsWith('temp-') && m['messageText'] == incoming['messageText'];
        });
        final exists = incomingId != null && _messages.any((m) => m['id']?.toString() == incomingId);
        if (!exists) {
          _messages.add(incoming);
        }
      });
      _scrollToBottom();
    } else if (type == 'TYPING' && ev['senderRole'] == 'CUSTOMER') {
      setState(() => _peerTyping = true);
      _typingHideTimer?.cancel();
      _typingHideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _peerTyping = false);
      });
    }
  }

  void _notifyTyping() {
    if (_typingThrottle?.isActive ?? false) return;
    _wsService.send({
      'type': 'TYPING',
      'orderNumber': widget.orderNumber,
      'senderRole': 'EDITOR',
    });
    _typingThrottle = Timer(const Duration(seconds: 2), () {});
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _wsService.dispose();
    _pollTimer?.cancel();
    _recordTimer?.cancel();
    _typingHideTimer?.cancel();
    _typingThrottle?.cancel();
    AudioVoiceService.cancelRecording();
    AudioVoiceService.stop();
    _msgController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _fetchMessages({bool scroll = false}) async {
    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}/messages'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        final parsed = data.map((e) => Map<String, dynamic>.from(e)).toList();
        final hadDifferentCount = parsed.length != _messages.length;
        if (mounted) {
          setState(() {
            _messages = parsed;
            _isLoading = false;
          });
          if (scroll || hadDifferentCount) {
            _scrollToBottom();
          }
        }
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = (customText ?? _msgController.text).trim();
    if (text.isEmpty) return;

    if (customText == null) {
      _msgController.clear();
    }

    final tempMsg = {
      'id': 'temp-${DateTime.now().millisecondsSinceEpoch}',
      'orderNumber': widget.orderNumber,
      'senderType': 'EDITOR',
      'senderName': widget.editorName,
      'messageText': text,
      'createdAt': 'Sending...',
    };

    setState(() {
      _messages.add(tempMsg);
    });
    _scrollToBottom();

    try {
      await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}/messages'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'senderType': 'EDITOR',
          'senderName': widget.editorName,
          'messageText': text,
        }),
      );
      await _fetchMessages(scroll: true);
    } catch (_) {}
  }

  Future<void> _toggleMicRecording() async {
    if (_isUploadingVoice) return;

    if (!_isRecordingVoice) {
      final started = await AudioVoiceService.startRecording();
      if (!started) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Color(0xFF9F1239),
              content: Text('Please allow microphone permission in browser to record voice notes.'),
            ),
          );
        }
        return;
      }

      _recordTimer?.cancel();
      setState(() {
        _isRecordingVoice = true;
        _recordSeconds = 0;
      });
      _recordTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _recordSeconds++);
      });
    } else {
      _recordTimer?.cancel();
      final recordedSec = _recordSeconds < 1 ? 1 : _recordSeconds;
      setState(() {
        _isRecordingVoice = false;
        _isUploadingVoice = true;
      });

      final audioUrl = await AudioVoiceService.stopAndUploadRecording();
      if (!mounted) return;

      if (audioUrl == null || audioUrl.isEmpty) {
        setState(() {
          _isUploadingVoice = false;
          _recordSeconds = 0;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFB91C1C),
            content: Text('Could not upload recorded voice note. Check backend & mic.'),
          ),
        );
        return;
      }

      final durLabel = '0:${recordedSec.toString().padLeft(2, '0')}';
      try {
        await AuthHttp.post(
          Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}/messages'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'senderType': 'EDITOR',
            'senderName': widget.editorName,
            'messageText': 'Voice Note ($durLabel)',
            'audioUrl': audioUrl,
          }),
        );
        await _fetchMessages(scroll: true);
      } catch (_) {}

      if (mounted) {
        setState(() {
          _isUploadingVoice = false;
          _recordSeconds = 0;
        });
      }
    }
  }

  void _cancelMicRecording() {
    _recordTimer?.cancel();
    AudioVoiceService.cancelRecording();
    setState(() {
      _isRecordingVoice = false;
      _recordSeconds = 0;
    });
  }

  void _toggleVoicePlayback(Map<String, dynamic> msg, String msgKey) {
    if (_playingVoiceMsgKey == msgKey) {
      AudioVoiceService.stop();
      setState(() => _playingVoiceMsgKey = null);
      return;
    }

    final audioUrl = (msg['audioUrl'] ?? '').toString().trim();
    final msgText = (msg['messageText'] ?? 'Voice note').toString();
    setState(() => _playingVoiceMsgKey = msgKey);
    AudioVoiceService.speakOrPlay(
      text: msgText,
      audioUrl: audioUrl.isNotEmpty ? audioUrl : null,
      onEnded: () {
        if (mounted) setState(() => _playingVoiceMsgKey = null);
      },
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _formatTime(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    if (s.isEmpty) return '';
    final dt = DateTime.tryParse(s);
    if (dt != null) {
      final hh = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
      final mm = dt.minute.toString().padLeft(2, '0');
      final ampm = dt.hour >= 12 ? 'PM' : 'AM';
      return '$hh:$mm $ampm';
    }
    return s;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F1EC),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(68),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF5B122F), Color(0xFF881337)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF5B122F).withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFFFFFDF9)),
                    onPressed: () => Navigator.pop(context),
                  ),
                  CircleAvatar(
                    radius: 17,
                    backgroundColor: const Color(0xFFFFFDF9),
                    child: Text(
                      widget.orderNumber.replaceAll(RegExp(r'[^0-9]'), '').takeLast(2),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w900, color: Color(0xFF881337)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Order #${widget.orderNumber}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 15, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          _peerTyping ? 'Client is typing...' : 'Direct Client Chat • Live Sync',
                          style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFFFFFDF9), size: 20),
                    tooltip: 'Refresh Messages',
                    onPressed: () => _fetchMessages(scroll: true),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Column(
        children: [
          // Message List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF881337)))
                : _messages.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: const BoxDecoration(color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                                child: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF9F1239), size: 32),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No messages yet for #${widget.orderNumber}',
                                style: const TextStyle(color: Color(0xFF1F1619), fontSize: 14, fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Send a quick update or record a voice note for your client below.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.all(14),
                        itemCount: _messages.length,
                        itemBuilder: (context, index) {
                          final msg = _messages[index];
                          final isEditor = msg['senderType'] == 'EDITOR';
                          final audioUrl = (msg['audioUrl'] ?? '').toString().trim();
                          final isVoice = audioUrl.isNotEmpty || msg['isVoice'] == true;
                          final msgKey = (msg['id'] ?? 'idx-$index').toString();
                          final isPlaying = _playingVoiceMsgKey == msgKey;

                          return Align(
                            alignment: isEditor ? Alignment.centerRight : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              decoration: BoxDecoration(
                                color: isEditor ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
                                borderRadius: BorderRadius.only(
                                  topLeft: const Radius.circular(16),
                                  topRight: const Radius.circular(16),
                                  bottomLeft: Radius.circular(isEditor ? 16 : 4),
                                  bottomRight: Radius.circular(isEditor ? 4 : 16),
                                ),
                                border: Border.all(
                                  color: isEditor ? const Color(0xFF881337) : const Color(0xFFE7DFD8),
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF1F1619).withValues(alpha: 0.05),
                                    blurRadius: 6,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                              child: Column(
                                crossAxisAlignment: isEditor ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                children: [
                                  if (!isEditor && (msg['senderName'] ?? '').toString().isNotEmpty) ...[
                                    Text(
                                      msg['senderName'].toString(),
                                      style: const TextStyle(color: Color(0xFF9F1239), fontSize: 10.5, fontWeight: FontWeight.w800),
                                    ),
                                    const SizedBox(height: 3),
                                  ],
                                  if (isVoice) ...[
                                    InkWell(
                                      onTap: () => _toggleVoicePlayback(msg, msgKey),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
                                            color: isEditor ? const Color(0xFFFFFDF9) : const Color(0xFF881337),
                                            size: 28,
                                          ),
                                          const SizedBox(width: 8),
                                          Row(
                                            children: List.generate(14, (i) {
                                              final height = [8.0, 14.0, 18.0, 10.0, 16.0, 20.0, 12.0, 17.0, 14.0, 9.0, 15.0, 18.0, 10.0, 7.0][i];
                                              return Container(
                                                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                                                width: 3,
                                                height: height,
                                                decoration: BoxDecoration(
                                                  color: isPlaying
                                                      ? (isEditor ? const Color(0xFFFDA4AF) : const Color(0xFFBE123C))
                                                      : (isEditor ? Colors.white60 : const Color(0xFFD6CEC8)),
                                                  borderRadius: BorderRadius.circular(2),
                                                ),
                                              );
                                            }),
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              (msg['messageText'] ?? 'Voice Note').toString(),
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: isEditor ? const Color(0xFFFFFDF9) : const Color(0xFF1F1619),
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ] else ...[
                                    Text(
                                      (msg['messageText'] ?? '').toString(),
                                      style: TextStyle(
                                        color: isEditor ? const Color(0xFFFFFDF9) : const Color(0xFF1F1619),
                                        fontSize: 13.5,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 5),
                                  Text(
                                    _formatTime(msg['createdAt']),
                                    style: TextStyle(
                                      color: isEditor ? const Color(0xFFFFE4E6) : const Color(0xFF8C7A7F),
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),

          // Live Recording Banner
          if (_isRecordingVoice || _isUploadingVoice)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: const Color(0xFFFFE4E6),
              child: Row(
                children: [
                  const Icon(Icons.mic_rounded, color: Color(0xFF9F1239), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isUploadingVoice
                          ? 'Uploading recorded voice note...'
                          : 'Recording voice note • 0:${_recordSeconds.toString().padLeft(2, '0')} (Tap Stop to send)',
                      style: const TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (_isRecordingVoice)
                    TextButton(
                      onPressed: _cancelMicRecording,
                      child: const Text('Cancel', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11.5, fontWeight: FontWeight.bold)),
                    ),
                ],
              ),
            ),

          // Quick Reply Chips Bar
          Container(
            height: 42,
            decoration: const BoxDecoration(
              color: Color(0xFFFFFDF9),
              border: Border(top: BorderSide(color: Color(0xFFE7DFD8))),
            ),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              itemCount: _cannedSnippets.length,
              separatorBuilder: (context, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final snippet = _cannedSnippets[index];
                return GestureDetector(
                  onTap: () => _sendMessage(snippet),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F1EC),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE7DFD8)),
                    ),
                    child: Text(
                      snippet,
                      style: const TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ),
                );
              },
            ),
          ),

          // Clean Input Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0xFFFFFDF9),
              border: Border(top: BorderSide(color: Color(0xFFE7DFD8))),
            ),
            child: SafeArea(
              child: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: _isRecordingVoice ? const Color(0xFFBE123C) : const Color(0xFFFFE4E6),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: Icon(
                        _isRecordingVoice ? Icons.stop_rounded : Icons.mic_rounded,
                        color: _isRecordingVoice ? Colors.white : const Color(0xFF881337),
                        size: 20,
                      ),
                      tooltip: _isRecordingVoice ? 'Stop & Send Voice Note' : 'Record Real Voice Note',
                      onPressed: _toggleMicRecording,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      onChanged: (_) => _notifyTyping(),
                      style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: 'Message your client...',
                        hintStyle: const TextStyle(color: Color(0xFF8C7A7F), fontSize: 12.5),
                        filled: true,
                        fillColor: const Color(0xFFF6F1EC),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: const BorderSide(color: Color(0xFFE7DFD8)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: const BorderSide(color: Color(0xFFE7DFD8)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: const BorderSide(color: Color(0xFF881337)),
                        ),
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: const BoxDecoration(color: Color(0xFF881337), shape: BoxShape.circle),
                    child: IconButton(
                      icon: const Icon(Icons.send_rounded, color: Color(0xFFFFFDF9), size: 18),
                      onPressed: () => _sendMessage(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

extension StringTakeLast on String {
  String takeLast(int n) {
    if (length <= n) return this;
    return substring(length - n);
  }
}
