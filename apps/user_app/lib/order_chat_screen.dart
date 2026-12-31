import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'services/audio_voice_service.dart';
import 'services/realtime_ws_service.dart';
import 'live_sync_review_room_screen.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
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

class _OrderChatScreenState extends State<OrderChatScreen> with WidgetsBindingObserver {
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  bool _isSending = false;
  bool _isRecordingVoice = false;
  bool _isUploadingVoice = false;
  bool _peerTyping = false;
  int _recordSeconds = 0;
  Timer? _recordTimer;
  Timer? _pollTimer;
  Timer? _typingHideTimer;
  Timer? _typingThrottle;
  String? _playingVoiceKey;
  final String _senderName = 'Customer';

  late final RealtimeWsService _wsService;
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _wsService = RealtimeWsService(orderNumber: widget.orderNumber, role: 'CUSTOMER');
    _wsSub = _wsService.events.listen(_handleWsEvent);
    _wsService.connect();

    _fetchMessages(scroll: true);
    _startPollTimer();
  }

  void _startPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) _fetchMessages(scroll: false);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pollTimer?.cancel();
      AudioVoiceService.stop();
      if (mounted && _playingVoiceKey != null) setState(() => _playingVoiceKey = null);
    } else if (state == AppLifecycleState.resumed) {
      _wsService.connect();
      _startPollTimer();
      _fetchMessages(scroll: false);
    }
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
    } else if (type == 'TYPING' && ev['senderRole'] == 'EDITOR') {
      setState(() => _peerTyping = true);
      _typingHideTimer?.cancel();
      _typingHideTimer = Timer(const Duration(seconds: 3), () {
        if (mounted) setState(() => _peerTyping = false);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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

  void _notifyTyping() {
    if (_typingThrottle?.isActive ?? false) return;
    _wsService.send({
      'type': 'TYPING',
      'orderNumber': widget.orderNumber,
      'senderRole': 'CUSTOMER',
    });
    _typingThrottle = Timer(const Duration(seconds: 2), () {});
  }

  Future<void> _openLiveWatchParty() async {
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        final ord = Map<String, dynamic>.from(jsonDecode(res.body));
        AppNavigation.pushUnique(
          context,
          routeName: 'watch-party/${widget.orderNumber}',
          builder: (_) => LiveSyncReviewRoomScreen(
            order: ord,
            currentRole: 'CLIENT',
            currentUserName: _senderName,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _fetchMessages({bool scroll = false}) async {
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}/messages'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        final parsed = data.map((e) => Map<String, dynamic>.from(e)).toList();
        final changed = parsed.length != _messages.length;
        if (mounted) {
          setState(() {
            _messages = parsed;
            _isLoading = false;
          });
          if (scroll || changed) _scrollToBottom();
        }
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _sendMessage() async {
    if (_isSending) return;
    final text = _msgController.text.trim();
    if (text.isEmpty) return;

    _msgController.clear();
    _isSending = true;

    final tempId = 'temp-${DateTime.now().millisecondsSinceEpoch}';
    final tempMsg = {
      'id': tempId,
      'orderNumber': widget.orderNumber,
      'senderType': 'CUSTOMER',
      'senderName': _senderName,
      'messageText': text,
      'createdAt': DateTime.now().toIso8601String(),
    };

    setState(() {
      _messages.add(tempMsg);
    });
    _scrollToBottom();

    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}/messages'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'senderType': 'CUSTOMER',
          'senderName': _senderName,
          'messageText': text,
        }),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (mounted) {
          setState(() => _messages.removeWhere((m) => m['id'] == tempId));
          _msgController.text = text;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: Color(0xFFDC2626), content: Text('Failed to send message. Please retry.')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _messages.removeWhere((m) => m['id'] == tempId));
        _msgController.text = text;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFFDC2626), content: Text(AuthHttp.friendlyError(e))),
        );
      }
    } finally {
      _isSending = false;
    }
  }

  Future<void> _toggleMicRecording() async {
    if (_isUploadingVoice) return;
    if (!_isRecordingVoice) {
      final started = await AudioVoiceService.startRecording();
      if (!started) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Please allow microphone access in your browser.')),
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
      final sec = _recordSeconds < 1 ? 1 : _recordSeconds;
      setState(() {
        _isRecordingVoice = false;
        _isUploadingVoice = true;
      });
      final audioUrl = await AudioVoiceService.stopAndUploadRecording();
      if (!mounted) return;
      if (audioUrl != null && audioUrl.isNotEmpty) {
        final durLabel = '0:${sec.toString().padLeft(2, '0')}';
        try {
          await AuthHttp.post(
            Uri.parse('${ApiConfig.baseUrl}/api/orders/${widget.orderNumber}/messages'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'senderType': 'CUSTOMER',
              'senderName': _senderName,
              'messageText': 'Voice Note ($durLabel)',
              'audioUrl': audioUrl,
            }),
          );
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _isUploadingVoice = false;
          _recordSeconds = 0;
        });
      }
    }
  }

  void _toggleVoicePlayback(Map<String, dynamic> msg, String key) {
    if (_playingVoiceKey == key) {
      AudioVoiceService.stop();
      setState(() => _playingVoiceKey = null);
      return;
    }
    final audioUrl = (msg['audioUrl'] ?? '').toString().trim();
    final text = (msg['messageText'] ?? 'Voice note').toString();
    setState(() => _playingVoiceKey = key);
    AudioVoiceService.speakOrPlay(
      text: text,
      audioUrl: audioUrl.isNotEmpty ? audioUrl : null,
      onEnded: () {
        if (mounted) setState(() => _playingVoiceKey = null);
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF6F2EA),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D0D0D),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0D0D0D), Color(0xFF171717)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border(bottom: BorderSide(color: Color(0xFF262626), width: 1)),
          ),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: const Color(0xFFF59E0B),
              child: Text(
                widget.editorName.split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join(),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w900, color: Color(0xFF0D0D0D)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.editorName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                  ValueListenableBuilder<bool>(
                    valueListenable: _wsService.isConnected,
                    builder: (_, connected, _) => Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: connected ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          _peerTyping
                              ? 'Editor is typing...'
                              : (connected ? 'Live Studio Chat' : 'Connecting...'),
                          style: TextStyle(
                            color: connected ? const Color(0xFF4ADE80) : const Color(0xFFFBBF24),
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.podcasts_rounded, color: Colors.white),
            tooltip: 'Open Live Watch Party',
            onPressed: _openLiveWatchParty,
          ),
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: () => _fetchMessages(scroll: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // Pinned Order ID Banner
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
            decoration: const BoxDecoration(
              color: Color(0xFFFFF1F2),
              border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Order #${widget.orderNumber}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Color(0xFF9F1239))),
                const Text('Direct Studio Chat', style: TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
              ],
            ),
          ),

          // Messages List
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: Color(0xFFE11D48)))
                : ListView.builder(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final msg = _messages[index];
                      final isMe = msg['senderType'] == 'CUSTOMER';
                      final audioUrl = (msg['audioUrl'] ?? '').toString().trim();
                      final isVoice = audioUrl.isNotEmpty || msg['isVoice'] == true;
                      final msgKey = (msg['id'] ?? 'idx-$index').toString();
                      final isPlaying = _playingVoiceKey == msgKey;

                      return Align(
                        alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                          decoration: BoxDecoration(
                            color: isMe ? const Color(0xFF0F172A) : Colors.white,
                            border: isMe ? null : Border.all(color: const Color(0xFFE2E8F0)),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(16),
                              topRight: const Radius.circular(16),
                              bottomLeft: Radius.circular(isMe ? 16 : 4),
                              bottomRight: Radius.circular(isMe ? 4 : 16),
                            ),
                            boxShadow: [
                              BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 4, offset: const Offset(0, 2)),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                            children: [
                              if (isVoice)
                                InkWell(
                                  onTap: () => _toggleVoicePlayback(msg, msgKey),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill,
                                        color: isMe ? Colors.white : Colors.pink.shade700,
                                        size: 26,
                                      ),
                                      const SizedBox(width: 8),
                                      Flexible(
                                        child: Text(
                                          (msg['messageText'] ?? 'Voice Note').toString(),
                                          style: TextStyle(
                                            color: isMe ? Colors.white : Colors.black87,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                Text(
                                  (msg['messageText'] ?? '').toString(),
                                  style: TextStyle(
                                    color: isMe ? Colors.white : Colors.black87,
                                    fontSize: 14,
                                  ),
                                ),
                              const SizedBox(height: 4),
                              Text(
                                isMe ? 'Sent' : (msg['senderName'] ?? widget.editorName).toString(),
                                style: TextStyle(
                                  color: isMe ? Colors.white70 : Colors.grey.shade500,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),

          if (_isRecordingVoice || _isUploadingVoice)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: Colors.pink.shade50,
              child: Row(
                children: [
                  const Icon(Icons.mic_rounded, color: Colors.red, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isUploadingVoice
                          ? 'Uploading voice note...'
                          : 'Recording 0:${_recordSeconds.toString().padLeft(2, '0')} (Tap Stop mic to send)',
                      style: TextStyle(color: Colors.pink.shade900, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),

          // Chat Input Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: Colors.white,
            child: SafeArea(
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      _isRecordingVoice ? Icons.stop_circle_rounded : Icons.mic,
                      color: _isRecordingVoice ? Colors.red : Color(0xFFE11D48),
                    ),
                    onPressed: _toggleMicRecording,
                  ),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F3F6),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: TextField(
                        controller: _msgController,
                        onChanged: (_) => _notifyTyping(),
                        onSubmitted: (_) => _sendMessage(),
                        decoration: const InputDecoration(
                          hintText: 'Type instructions or timestamp (e.g. 0:15)...',
                          hintStyle: TextStyle(fontSize: 13, color: Colors.grey),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleAvatar(
                    backgroundColor: const Color(0xFFE11D48),
                    radius: 20,
                    child: IconButton(
                      icon: const Icon(Icons.send, color: Colors.white, size: 18),
                      onPressed: _sendMessage,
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
