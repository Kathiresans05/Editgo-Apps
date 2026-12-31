import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'services/audio_voice_service.dart';
import 'services/realtime_ws_service.dart';
import 'services/webrtc_live_service.dart';
import 'player/video_player_controller.dart';
import 'player/video_player_widget.dart';
import 'upload/web_upload_helper.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class LiveSyncReviewRoomScreen extends StatefulWidget {
  final Map<String, dynamic> order;
  final String currentRole; // 'EDITOR' or 'CLIENT'
  final String currentUserName;

  const LiveSyncReviewRoomScreen({
    super.key,
    required this.order,
    this.currentRole = 'EDITOR',
    this.currentUserName = 'Editor',
  });

  @override
  State<LiveSyncReviewRoomScreen> createState() => _LiveSyncReviewRoomScreenState();
}

class _LiveSyncReviewRoomScreenState extends State<LiveSyncReviewRoomScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  // Sync Room state
  bool _isPlaying = false;
  int _currentSecond = 0;
  int _totalSeconds = 45;
  int? _knownMediaDuration;
  String _liveDraftVideoUrl = '';
  String _liveMainVideoFilename = '';
  bool _previewRawClip = false;
  bool _isUploadingEditedDraft = false;
  String _controllerRole = 'EDITOR';
  String _liveStreamStatus = 'IDLE';
  String _requestedByRole = '';
  String _requestedByName = '';
  List<String> _participants = [];

  // Voice Notes
  List<Map<String, dynamic>> _voiceNotes = [];
  String? _currentlyPlayingVoiceNoteId;
  int _voicePlaybackProgress = 0;
  Timer? _voiceTimer;

  // Filter: 'ALL', 'PENDING', 'RESOLVED'
  String _voiceNoteFilter = 'ALL';

  // Voice Note Recording
  bool _isRecordingVoiceNote = false;
  int _recordingSeconds = 0;
  Timer? _recordTimer;
  final TextEditingController _voiceNoteNoteController = TextEditingController();

  // Live Stream Chat (0 = Voice Notes, 1 = Live Chat)
  int _activeCollabTab = 0;
  List<Map<String, dynamic>> _chatMessages = [];
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();

  // Floating Reactions
  final List<_ReactionParticle> _reactions = [];
  final Set<String> _seenReactionIds = {};
  Timer? _syncPollTimer;
  late AnimationController _pulseController;
  late final LiveVideoController _videoController;
  late final RealtimeWsService _ws;
  late final WebRtcLiveService _webrtc;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  int _lastSentPlayheadSec = -1;
  int _localActionSeq = 0;
  DateTime? _localActionLockUntil;

  @override
  void initState() {
    super.initState();
    _liveDraftVideoUrl = (widget.order['draftVideoUrl'] ?? '').toString().trim();
    _liveMainVideoFilename = (widget.order['mainVideoFilename'] ?? '').toString().trim();
    _videoController = LiveVideoController(
      onDurationKnown: (dur) {
        if (mounted && dur > 0) {
          setState(() {
            _knownMediaDuration = dur;
            _totalSeconds = dur;
            if (_currentSecond > _totalSeconds) _currentSecond = _totalSeconds;
          });
        }
      },
      onTimeChanged: (sec) {
        if (!mounted) return;
        final clamped = sec.clamp(0, _totalSeconds);
        if (clamped != _currentSecond) {
          setState(() => _currentSecond = clamped);
          if (_controllerRole == widget.currentRole && (clamped - _lastSentPlayheadSec).abs() >= 2) {
            _lastSentPlayheadSec = clamped;
            _updatePlayheadBackend();
          }
        }
      },
      onPlayStateChanged: (playing) {
        if (!mounted) return;
        if (playing == _isPlaying && _controllerRole == widget.currentRole) return;
        _localActionSeq++;
        _localActionLockUntil = DateTime.now().add(const Duration(milliseconds: 1200));
        setState(() {
          _isPlaying = playing;
          _controllerRole = widget.currentRole;
        });
        _updatePlayheadBackend();
      },
      onUserSeeked: (sec) {
        if (!mounted) return;
        final clamped = sec.clamp(0, _totalSeconds);
        _localActionSeq++;
        _localActionLockUntil = DateTime.now().add(const Duration(milliseconds: 1200));
        setState(() {
          _currentSecond = clamped;
          _controllerRole = widget.currentRole;
        });
        _lastSentPlayheadSec = clamped;
        _updatePlayheadBackend();
      },
    );
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    final orderNum = (widget.order['orderNumber'] ?? 'EDG-0400').toString();
    _ws = RealtimeWsService(orderNumber: orderNum, role: widget.currentRole);
    _webrtc = WebRtcLiveService(
      orderNumber: orderNum,
      role: widget.currentRole,
      wsService: _ws,
    );
    _ws.isConnected.addListener(_onWsConnChanged);
    _wsSub = _ws.events.listen(_handleWsEvent);
    _ws.connect();

    WidgetsBinding.instance.addObserver(this);
    _fetchRoomState();
    _fetchLiveChat();
    _startSyncPollTimer();
  }

  void _startSyncPollTimer() {
    _syncPollTimer?.cancel();
    _syncPollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      _fetchRoomState();
      if (!_ws.isConnected.value) _fetchLiveChat();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _syncPollTimer?.cancel();
      if (_isPlaying) {
        setState(() => _isPlaying = false);
        _videoController.syncPlayback(seconds: _currentSecond, isPlaying: false);
      }
      AudioVoiceService.stop();
    } else if (state == AppLifecycleState.resumed) {
      _ws.connect();
      _startSyncPollTimer();
      _fetchRoomState();
      _fetchLiveChat();
    }
  }

  void _onWsConnChanged() {
    if (!mounted) return;
    if (_ws.isConnected.value) {
      _webrtc.requestStreamIfActive();
    }
    setState(() {});
  }

  void _handleWsEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = (event['type'] ?? '').toString();
    if (type.startsWith('WEBRTC_')) {
      _webrtc.handleSignal(event);
      return;
    }
    if (type == 'CHAT_MESSAGE') {
      final rawMsg = event['message'];
      if (rawMsg is Map) {
        final msg = Map<String, dynamic>.from(rawMsg);
        final msgId = msg['id']?.toString();
        final dup = _chatMessages.any((m) =>
            (msgId != null && m['id']?.toString() == msgId) ||
            (m['senderName'] == msg['senderName'] &&
                m['messageText'] == msg['messageText'] &&
                m['senderType'] == msg['senderType'] &&
                m['id'] == null));
        if (!dup) {
          setState(() => _chatMessages.add(msg));
          _scrollChatToBottom();
        } else if (msgId != null) {
          _fetchLiveChat();
        }
      }
      return;
    }
    if (type == 'SYNC_STATE') {
      final data = event['payload'] ?? event['data'];
      if (data is Map) {
        _applyRoomState(Map<String, dynamic>.from(data));
      } else {
        _fetchRoomState();
      }
      return;
    }
    if (type == 'ORDER_UPDATED') {
      _fetchRoomState();
      return;
    }
    if (type == 'SYNC_REACTION') {
      final rawRx = event['payload'] ?? event['reaction'];
      if (rawRx is Map) {
        final rxId = rawRx['id']?.toString() ?? '';
        if (rxId.isNotEmpty && !_seenReactionIds.contains(rxId)) {
          _seenReactionIds.add(rxId);
          setState(() {
            _reactions.add(_ReactionParticle(
              id: rxId,
              emoji: (rawRx['emoji'] ?? '🔥').toString(),
              xRatio: 0.2 + (Random().nextDouble() * 0.6),
            ));
          });
          Timer(const Duration(milliseconds: 1800), () {
            if (mounted) {
              setState(() => _reactions.removeWhere((r) => r.isExpired));
            }
          });
        }
      }
      return;
    }
    if (type == 'SYNC_VOICE_NOTE' || type == 'SYNC_VOICE_RESOLVED') {
      _fetchRoomState();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _videoController.stopAndDispose();
    _syncPollTimer?.cancel();
    _ws.isConnected.removeListener(_onWsConnChanged);
    _wsSub?.cancel();
    _webrtc.dispose();
    _ws.dispose();
    _voiceTimer?.cancel();
    _recordTimer?.cancel();
    _pulseController.dispose();
    _voiceNoteNoteController.dispose();
    _chatController.dispose();
    _chatScrollController.dispose();
    AudioVoiceService.stop();
    super.dispose();
  }

  Future<void> _fetchLiveChat() async {
    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/messages'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        final List<dynamic> data = jsonDecode(res.body);
        final prevLen = _chatMessages.length;
        setState(() {
          _chatMessages = data.map((e) => Map<String, dynamic>.from(e)).toList();
        });
        if (_chatMessages.length > prevLen && _activeCollabTab == 1) {
          _scrollChatToBottom();
        }
      }
    } catch (_) {}
  }

  Future<void> _sendLiveChatMessage() async {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    _chatController.clear();

    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    final senderType = widget.currentRole == 'EDITOR' ? 'EDITOR' : 'CUSTOMER';
    setState(() {
      _chatMessages.add({
        'senderType': senderType,
        'senderName': widget.currentUserName,
        'messageText': text,
        'createdAt': DateTime.now().toIso8601String(),
      });
    });
    _scrollChatToBottom();

    try {
      await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/messages'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'senderType': senderType,
          'senderName': widget.currentUserName,
          'messageText': text,
        }),
      );
      _fetchLiveChat();
    } catch (_) {}
  }

  void _scrollChatToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_chatScrollController.hasClients) {
        _chatScrollController.animateTo(
          _chatScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _fetchRoomState() async {
    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    final int reqSeq = _localActionSeq;
    try {
      final res = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room'));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (mounted && data is Map) {
          final isPollLocked = reqSeq != _localActionSeq ||
              (_localActionLockUntil != null && DateTime.now().isBefore(_localActionLockUntil!));
          _applyRoomState(Map<String, dynamic>.from(data), skipPlaybackSync: isPollLocked);
        }
      }
    } catch (_) {}
  }

  void _applyRoomState(Map<String, dynamic> data, {bool skipPlaybackSync = false}) {
    if (!mounted) return;
    final prevStatus = _liveStreamStatus;
    setState(() {
            if (!skipPlaybackSync) {
              _controllerRole = data['controllerRole'] ?? _controllerRole;
            }
            _liveStreamStatus = (data['liveStreamStatus'] ?? 'IDLE').toString();
            _requestedByRole = (data['requestedByRole'] ?? '').toString();
            _requestedByName = (data['requestedByName'] ?? '').toString();
            final serverDraft = (data['draftVideoUrl'] ?? '').toString().trim();
            final serverMain = (data['mainVideoFilename'] ?? '').toString().trim();
            if (serverDraft != _liveDraftVideoUrl) {
              _liveDraftVideoUrl = serverDraft;
              if (serverDraft.isNotEmpty) {
                _previewRawClip = false;
                _knownMediaDuration = null;
              }
            }
            if (serverMain.isNotEmpty) {
              _liveMainVideoFilename = serverMain;
            }
            if (_knownMediaDuration == null && data['durationSeconds'] is num && (data['durationSeconds'] as num).toInt() > 0) {
              _totalSeconds = (data['durationSeconds'] as num).toInt();
            }
            if (data['activeParticipants'] is List) {
              _participants = (data['activeParticipants'] as List).map((e) => e.toString()).toList();
            }

            final peerEndedLive = prevStatus == 'LIVE' && (_liveStreamStatus == 'IDLE' || _liveStreamStatus == 'DECLINED');
            if (peerEndedLive) {
              _isPlaying = false;
              _videoController.syncPlayback(seconds: _currentSecond, isPlaying: false);
              _webrtc.stopBroadcast(notifyPeer: false);
              AudioVoiceService.stop();
            } else if (!skipPlaybackSync && _controllerRole != widget.currentRole) {
              if (data['currentPlayheadMs'] != null) {
                _currentSecond = (((data['currentPlayheadMs'] as num).toInt()) / 1000).toInt().clamp(0, _totalSeconds);
              }
              _isPlaying = data['isPlaying'] == true || data['playing'] == true;
              _videoController.syncPlayback(seconds: _currentSecond, isPlaying: _isPlaying);
            }

            // Sync 100% real voice notes from backend
            final backendVns = (data['voiceNotes'] as List?)?.map((v) => Map<String, dynamic>.from(v)).toList();
            if (backendVns != null) {
              _voiceNotes = backendVns.map((bVn) {
                bVn['isResolved'] = bVn['isResolved'] == true || bVn['resolved'] == true;
                bVn['waveform'] = bVn['waveform'] ?? [8, 14, 22, 30, 24, 16, 20, 28, 18, 10, 6, 2];
                return bVn;
              }).toList();
            }

            // Sync incoming live emoji reactions (track seen IDs so each animates once and expires cleanly)
            final backendRx = (data['reactions'] as List?)?.map((r) => Map<String, dynamic>.from(r)).toList();
            if (backendRx != null) {
              bool addedNewRx = false;
              for (var rx in backendRx) {
                final rxId = rx['id']?.toString() ?? '';
                if (rxId.isNotEmpty && !_seenReactionIds.contains(rxId)) {
                  _seenReactionIds.add(rxId);
                  _reactions.add(_ReactionParticle(
                    id: rxId,
                    emoji: (rx['emoji'] ?? '🔥').toString(),
                    xRatio: 0.2 + (Random().nextDouble() * 0.6),
                  ));
                  addedNewRx = true;
                }
              }
              if (addedNewRx) {
                Timer(const Duration(milliseconds: 1800), () {
                  if (mounted) {
                    setState(() {
                      _reactions.removeWhere((r) => r.isExpired);
                    });
                  }
                });
              }
            }
          });
  }

  Future<void> _updatePlayheadBackend() async {
    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    try {
      await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/playhead'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'currentPlayheadMs': _currentSecond * 1000,
          'isPlaying': _isPlaying,
          'controllerRole': _controllerRole,
        }),
      );
    } catch (_) {}
  }

  Future<void> _sendLiveAction(String action) async {
    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/$action'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'role': widget.currentRole,
          'name': widget.currentUserName,
          'controllerRole': widget.currentRole,
        }),
      );
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        setState(() {
          _liveStreamStatus = (data['liveStreamStatus'] ?? _liveStreamStatus).toString();
          _requestedByRole = (data['requestedByRole'] ?? '').toString();
          _requestedByName = (data['requestedByName'] ?? '').toString();
          _controllerRole = (data['controllerRole'] ?? _controllerRole).toString();
        });
      }
    } catch (_) {}
  }

  void _toggleStartStopVideo() {
    final nextPlay = !_isPlaying;
    _localActionSeq++;
    _localActionLockUntil = DateTime.now().add(const Duration(milliseconds: 1200));
    setState(() {
      _isPlaying = nextPlay;
      _controllerRole = widget.currentRole;
    });
    _videoController.syncPlayback(seconds: _currentSecond, isPlaying: nextPlay);
    _updatePlayheadBackend();
  }

  void _scrubTo(int second) {
    _localActionSeq++;
    _localActionLockUntil = DateTime.now().add(const Duration(milliseconds: 1200));
    setState(() {
      _currentSecond = second.clamp(0, _totalSeconds);
      _controllerRole = widget.currentRole;
    });
    _videoController.seekTo(_currentSecond);
    _lastSentPlayheadSec = _currentSecond;
    _updatePlayheadBackend();
  }

  void _triggerReaction(String emoji) {
    setState(() {
      _reactions.add(_ReactionParticle(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        emoji: emoji,
        xRatio: 0.25 + Random().nextDouble() * 0.5,
      ));
    });

    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    AuthHttp.post(
      Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/reaction'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'emoji': emoji,
        'senderName': widget.currentUserName,
        'senderRole': widget.currentRole,
      }),
    ).catchError((_) => http.Response("", 500));

    Timer(const Duration(milliseconds: 1800), () {
      if (mounted) {
        setState(() {
          _reactions.removeWhere((r) => r.isExpired);
        });
      }
    });
  }

  void _toggleVoiceNotePlay(Map<String, dynamic> vn) {
    final vnId = vn['id'];
    if (_currentlyPlayingVoiceNoteId == vnId) {
      _voiceTimer?.cancel();
      AudioVoiceService.stop();
      setState(() {
        _currentlyPlayingVoiceNoteId = null;
        _voicePlaybackProgress = 0;
      });
      return;
    }

    _voiceTimer?.cancel();
    AudioVoiceService.stop();

    setState(() {
      _currentlyPlayingVoiceNoteId = vnId;
      _voicePlaybackProgress = 0;
      _scrubTo(vn['timestampSecond']);
    });

    final text = (vn['transcription'] as String?) ?? 'Voice note playback';
    final audioUrl = vn['audioVoiceUrl']?.toString();
    AudioVoiceService.speakOrPlay(
      text: text,
      audioUrl: audioUrl,
      onEnded: () {
        if (!mounted) return;
        _voiceTimer?.cancel();
        setState(() {
          _currentlyPlayingVoiceNoteId = null;
          _voicePlaybackProgress = 0;
        });
      },
    );

    final duration = (vn['durationSeconds'] as int?) ?? 5;
    _voiceTimer = Timer.periodic(const Duration(milliseconds: 200), (timer) {
      if (!mounted) return;
      setState(() {
        _voicePlaybackProgress += 200;
        if (_voicePlaybackProgress >= duration * 1000) {
          timer.cancel();
          AudioVoiceService.stop();
          _currentlyPlayingVoiceNoteId = null;
          _voicePlaybackProgress = 0;
        }
      });
    });
  }

  void _toggleResolved(Map<String, dynamic> vn) {
    setState(() {
      vn['isResolved'] = !(vn['isResolved'] as bool? ?? false);
    });

    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    AuthHttp.put(
      Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/voice-notes/${vn['id']}/resolve'),
    ).catchError((_) => http.Response("", 500));
  }

  Future<void> _startRecordingVoiceNote() async {
    final started = await AudioVoiceService.startRecording();
    if (!started) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('Microphone permission required to record live voice notes.'),
          ),
        );
      }
      return;
    }

    if (!mounted) {
      AudioVoiceService.cancelRecording();
      return;
    }

    setState(() {
      _isRecordingVoiceNote = true;
      _recordingSeconds = 0;
      if (_isPlaying) _isPlaying = false;
    });

    _recordTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        _recordingSeconds++;
        if (_recordingSeconds >= 30) {
          _stopRecordingVoiceNote(save: true);
        }
      });
    });
  }

  Future<void> _stopRecordingVoiceNote({bool save = true}) async {
    _recordTimer?.cancel();
    final capturedDuration = _recordingSeconds;
    if (!save || capturedDuration < 1) {
      AudioVoiceService.cancelRecording();
      if (mounted) {
        setState(() {
          _isRecordingVoiceNote = false;
          _recordingSeconds = 0;
        });
      }
      return;
    }

    final newTimecode = '00:${_currentSecond.toString().padLeft(2, '0')}';
    final uploadedAudioUrl = await AudioVoiceService.stopAndUploadRecording();
    if (!mounted) return;

    if (uploadedAudioUrl == null || uploadedAudioUrl.isEmpty) {
      setState(() {
        _isRecordingVoiceNote = false;
        _recordingSeconds = 0;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text('Voice upload failed. Check mic input and backend server.'),
        ),
      );
      return;
    }

    _showSaveVoiceNoteDialog(newTimecode, capturedDuration, uploadedAudioUrl);
  }

  void _showSaveVoiceNoteDialog(String timecode, int duration, String audioUrl) {
    _voiceNoteNoteController.clear();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFAF6F0),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.mic, color: Colors.redAccent, size: 22),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Pin Voice Note', style: TextStyle(color: Color(0xFF241914), fontSize: 16, fontWeight: FontWeight.bold)),
                Text('$timecode • ${duration}s real mic audio', style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 12)),
              ],
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: const Color(0xFFF6F1EC), borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  const Icon(Icons.graphic_eq_rounded, color: Color(0xFF881337), size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Real ${duration}s mic audio uploaded', style: const TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w700)),
                  ),
                  Text('${duration}s', style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text('Optional Note / Label:', style: TextStyle(color: Color(0xFF475569), fontSize: 12, fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            TextField(
              controller: _voiceNoteNoteController,
              maxLines: 2,
              style: const TextStyle(color: Color(0xFF241914), fontSize: 13),
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0xFFF8FAFC),
                hintText: 'Optional title/note (e.g. Lower BGM here)',
                hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE0D5C5))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE0D5C5))),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _isRecordingVoiceNote = false;
                _recordingSeconds = 0;
              });
            },
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF6E5D53))),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
              final noteText = _voiceNoteNoteController.text.trim();
              final transcriptionText = noteText.isNotEmpty ? noteText : 'Voice message (${duration}s) at $timecode';
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);

              try {
                final res = await AuthHttp.post(
                  Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/voice-notes'),
                  headers: {'Content-Type': 'application/json'},
                  body: jsonEncode({
                    'timestampSecond': _currentSecond,
                    'timecodeFormatted': timecode,
                    'speakerName': widget.currentUserName,
                    'speakerRole': widget.currentRole,
                    'durationSeconds': duration,
                    'transcription': transcriptionText,
                    'audioVoiceUrl': audioUrl,
                  }),
                );
                if (res.statusCode == 200 && mounted) {
                  final createdVn = Map<String, dynamic>.from(jsonDecode(res.body));
                  createdVn['isResolved'] = false;
                  createdVn['waveform'] = [8, 14, 22, 30, 24, 16, 20, 28, 18, 10, 6, 2];
                  setState(() {
                    _voiceNotes.add(createdVn);
                    _isRecordingVoiceNote = false;
                    _recordingSeconds = 0;
                  });
                }
              } catch (_) {
                if (mounted) {
                  setState(() {
                    _isRecordingVoiceNote = false;
                    _recordingSeconds = 0;
                  });
                }
              }
              messenger.showSnackBar(
                SnackBar(
                  backgroundColor: const Color(0xFF881337),
                  content: Text('🎙️ Voice note pinned to timestamp $timecode!'),
                ),
              );
            },
            icon: const Icon(Icons.push_pin_rounded, size: 16, color: Colors.white),
            label: const Text('Pin to Timeline', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF881337),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }

  void _toggleControlRole() {
    final newRole = _controllerRole == 'EDITOR' ? 'CLIENT' : 'EDITOR';
    setState(() {
      _controllerRole = newRole;
    });
    _updatePlayheadBackend();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFFD95D24),
        content: Text('🎮 Playhead control transferred to ${_controllerRole == "EDITOR" ? "Editor" : "Client"}'),
      ),
    );
  }

  List<Map<String, dynamic>> get _filteredVoiceNotes {
    if (_voiceNoteFilter == 'PENDING') {
      return _voiceNotes.where((vn) => vn['isResolved'] != true).toList();
    }
    if (_voiceNoteFilter == 'RESOLVED') {
      return _voiceNotes.where((vn) => vn['isResolved'] == true).toList();
    }
    return _voiceNotes;
  }

  @override
  Widget build(BuildContext context) {
    final orderNum = widget.order['orderNumber'] ?? 'EDG-0400';
    final category = widget.order['categoryName'] ?? 'Instagram Reel';

    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _videoController.stopAndDispose();
          _webrtc.dispose();
          AudioVoiceService.stop();
        }
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF6F1EC),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(66),
        child: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF5B122F), Color(0xFF881337)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFFFFFDF9)),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 4),
                  // Title Area with Zero-Overflow protection
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            FadeTransition(
                              opacity: _pulseController,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFB7185),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Text(
                              'LIVE WATCH PARTY',
                              style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(6)),
                              child: Text(orderNum, style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 10, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                        Text(
                          '${_ws.isConnected.value ? 'WS Live' : 'Syncing'} • ${_participants.firstWhere((p) => !p.contains(widget.currentUserName), orElse: () => "Client")}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5),
                        ),
                      ],
                    ),
                  ),
                  // Control Switch Pill
                  InkWell(
                    onTap: _toggleControlRole,
                    borderRadius: BorderRadius.circular(20),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: _controllerRole == widget.currentRole ? const Color(0xFFFFFDF9) : Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.gamepad_rounded,
                            color: _controllerRole == widget.currentRole ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
                            size: 14,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _controllerRole == widget.currentRole ? 'You Control' : 'Peer Controls',
                            style: TextStyle(
                              color: _controllerRole == widget.currentRole ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth >= 850;

          if (isDesktop) {
            // DESKTOP SPLIT STUDIO LAYOUT (60% Video Cinema + 40% Collab Panel)
            return Row(
              children: [
                Expanded(
                  flex: 6,
                  child: Container(
                    color: const Color(0xFF241914),
                    child: Column(
                      children: [
                        _buildLiveSessionBanner(),
                        Expanded(child: _buildSyncedPlayer(orderNum, category, isDesktop: true)),
                        _buildReactionBar(isDesktop: true),
                      ],
                    ),
                  ),
                ),
                Container(width: 1, color: const Color(0xFFE0D5C5)),
                Expanded(
                  flex: 4,
                  child: Container(
                    color: Colors.white,
                    child: Column(
                      children: [
                        _buildCollabHeader(),
                        if (_activeCollabTab == 0) _buildFilterTabs(),
                        Expanded(
                          child: _activeCollabTab == 0 ? _buildVoiceNotesList() : _buildLiveChatList(),
                        ),
                        _activeCollabTab == 0
                            ? _buildBottomRecordingBar(isDesktop: true)
                            : _buildBottomChatBar(),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }

          // MOBILE FLUID LAYOUT (< 850px)
          return Column(
            children: [
              _buildLiveSessionBanner(),
              _buildSyncedPlayer(orderNum, category, isDesktop: false),
              _buildReactionBar(isDesktop: false),
              _buildCollabHeader(),
              if (_activeCollabTab == 0) _buildFilterTabs(),
              Expanded(
                child: _activeCollabTab == 0 ? _buildVoiceNotesList() : _buildLiveChatList(),
              ),
              _activeCollabTab == 0
                  ? _buildBottomRecordingBar(isDesktop: false)
                  : _buildBottomChatBar(),
            ],
          );
        },
      ),
    ),
    );
  }

  Widget _buildLiveSessionBanner() {
    final isPeerRequest = _liveStreamStatus == 'REQUESTED' && _requestedByRole != widget.currentRole;
    final isMyRequest = _liveStreamStatus == 'REQUESTED' && _requestedByRole == widget.currentRole;
    final isLive = _liveStreamStatus == 'LIVE';

    Color bgColor = const Color(0xFF2D141F);
    String title = 'Watch Party Standby';
    if (isLive) {
      bgColor = const Color(0xFF881337);
      title = 'LIVE STREAM TOGETHER';
    } else if (isPeerRequest) {
      bgColor = const Color(0xFF9F1239);
      title = '${_requestedByName.isNotEmpty ? _requestedByName : 'Peer'} wants to Go Live!';
    } else if (isMyRequest) {
      bgColor = const Color(0xFF701A3C);
      title = 'Waiting for peer to accept Live...';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: bgColor,
      child: Row(
        children: [
          Icon(
            isLive ? Icons.sensors_rounded : Icons.live_tv_rounded,
            color: isLive ? const Color(0xFFFDA4AF) : const Color(0xFFFFE4E6),
            size: 16,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
            ),
          ),
          if (isPeerRequest) ...[
            ElevatedButton(
              onPressed: () => _sendLiveAction('accept-live'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFFFFDF9),
                foregroundColor: const Color(0xFF881337),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Accept & Start', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 6),
            TextButton(
              onPressed: () => _sendLiveAction('decline-live'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
              ),
              child: const Text('Decline', style: TextStyle(fontSize: 11)),
            ),
          ] else if (isMyRequest) ...[
            OutlinedButton(
              onPressed: () => _sendLiveAction('end-live'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Cancel Request', style: TextStyle(fontSize: 11)),
            ),
          ] else if (isLive) ...[
            ValueListenableBuilder<bool>(
              valueListenable: _webrtc.hasLocalStream,
              builder: (_, broadcasting, _) {
                if (broadcasting) {
                  return OutlinedButton.icon(
                    onPressed: () => _webrtc.stopBroadcast(),
                    icon: const Icon(Icons.stop_screen_share_rounded, size: 13),
                    label: const Text('Stop Cast', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFFFE4E6),
                      side: const BorderSide(color: Color(0xFFFDA4AF)),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  );
                }
                return ElevatedButton.icon(
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final ok = await _webrtc.startBroadcast(screenShare: true);
                    if (!ok && mounted) {
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Screen share permission cancelled or unavailable.')),
                      );
                    }
                  },
                  icon: const Icon(Icons.screen_share_rounded, size: 13),
                  label: const Text('Share Screen', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFFDF9),
                    foregroundColor: const Color(0xFF881337),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                );
              },
            ),
            const SizedBox(width: 6),
            ElevatedButton.icon(
              onPressed: _toggleStartStopVideo,
              icon: Icon(_isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 15),
              label: Text(_isPlaying ? 'Pause' : 'Play', style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFBE123C),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: () {
                _localActionSeq++;
                _localActionLockUntil = DateTime.now().add(const Duration(milliseconds: 1200));
                setState(() => _isPlaying = false);
                _videoController.syncPlayback(seconds: _currentSecond, isPlaying: false);
                AudioVoiceService.stop();
                _webrtc.stopBroadcast();
                _sendLiveAction('end-live');
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white70,
                side: const BorderSide(color: Colors.white38),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('End Live', style: TextStyle(fontSize: 10.5)),
            ),
          ] else ...[
            ElevatedButton.icon(
              onPressed: () => _sendLiveAction('request-live'),
              icon: const Icon(Icons.podcasts_rounded, size: 14),
              label: const Text('Request Live Stream', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF9F1239),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _uploadEditedVideoInWatchParty() async {
    if (_isUploadingEditedDraft) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _isUploadingEditedDraft = true);
    try {
      final uploaded = await WebUploadHelper.pickAndUploadVideo();
      if (!mounted) return;
      if (uploaded == null || uploaded['storedName'] == null) {
        setState(() => _isUploadingEditedDraft = false);
        return;
      }
      final stored = uploaded['storedName'].toString();
      final downloadUrl = '${ApiConfig.baseUrl}/api/media/download/$stored';
      final orderNum = (widget.order['orderNumber'] ?? '').toString();
      final deliverRes = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/deliver'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'draftVideoUrl': downloadUrl,
          'deliveryNotes': 'Edited draft uploaded live inside Watch Party for client review.',
        }),
      );
      if (!mounted) return;
      if (deliverRes.statusCode == 200) {
        setState(() {
          _liveDraftVideoUrl = downloadUrl;
          _previewRawClip = false;
          _knownMediaDuration = null;
          _currentSecond = 0;
          _isUploadingEditedDraft = false;
        });
        messenger.showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF881337),
            content: Text('Edited draft uploaded! Client Watch Party is now synced to your edit.'),
          ),
        );
        _fetchRoomState();
      } else {
        setState(() => _isUploadingEditedDraft = false);
        messenger.showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text('Draft delivery failed (HTTP ${deliverRes.statusCode}).')),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isUploadingEditedDraft = false);
        messenger.showSnackBar(
          const SnackBar(backgroundColor: Colors.redAccent, content: Text('Failed to upload edited video.')),
        );
      }
    }
  }

  Widget _buildSyncedPlayer(String orderNum, String category, {required bool isDesktop}) {
    final screenH = MediaQuery.of(context).size.height;
    final mobileBoxHeight = (screenH * 0.31).clamp(195.0, 232.0);
    final mobileVideoHeight = (screenH * 0.21).clamp(130.0, 162.0);

    final draft = _liveDraftVideoUrl.trim();
    final rawFile = _liveMainVideoFilename.trim();
    final resolvedDraft = draft.contains('/api/media/download/')
        ? draft.replaceFirst('/api/media/download/', '/api/media/stream/')
        : (draft.startsWith('http') || draft.isEmpty ? draft : '${ApiConfig.baseUrl}$draft');
    final rawStream = rawFile.startsWith('http')
        ? rawFile
        : (rawFile.isNotEmpty ? '${ApiConfig.baseUrl}/api/media/stream/$rawFile' : '');

    final hasEditedDraft = resolvedDraft.isNotEmpty;
    final showingRaw = !hasEditedDraft && _previewRawClip || (hasEditedDraft && _previewRawClip);
    final activeUrl = showingRaw ? rawStream : resolvedDraft;

    return Container(
      width: double.infinity,
      height: isDesktop ? double.infinity : mobileBoxHeight,
      decoration: const BoxDecoration(
        color: Color(0xFF241914),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Live Uploaded / Delivered Video Playback or WebRTC Live Viewport
          Center(
            child: ListenableBuilder(
              listenable: Listenable.merge([_webrtc.hasRemoteStream, _webrtc.hasLocalStream]),
              builder: (_, _) {
                if (_webrtc.hasRemoteStream.value) {
                  return SizedBox(
                    width: isDesktop ? 380 : 290,
                    child: _webrtc.buildVideoView(height: isDesktop ? 380 : mobileVideoHeight, isLocal: false),
                  );
                }
                if (_webrtc.hasLocalStream.value) {
                  return SizedBox(
                    width: isDesktop ? 380 : 290,
                    child: _webrtc.buildVideoView(height: isDesktop ? 380 : mobileVideoHeight, isLocal: true),
                  );
                }
                return activeUrl.isNotEmpty
                    ? SizedBox(
                        width: isDesktop ? 360 : 280,
                        child: LiveVideoPlayerWidget(
                          key: ValueKey('sync-$activeUrl'),
                          videoUrl: activeUrl,
                          height: isDesktop ? 380 : mobileVideoHeight,
                          controller: _videoController,
                        ),
                      )
                    : Container(
                    width: isDesktop ? 380 : 290,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1714),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white12, width: 1.5),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          widget.currentRole == 'EDITOR' ? Icons.cloud_upload_rounded : Icons.hourglass_top_rounded,
                          color: const Color(0xFFFB7185),
                          size: 28,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.currentRole == 'EDITOR'
                              ? 'Upload Edited Video for Review'
                              : 'Waiting for Editor\'s Edited Draft',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          widget.currentRole == 'EDITOR'
                              ? 'Upload your edited cut so client can watch & pin voice notes.'
                              : 'Editor has not uploaded the edited draft yet.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white60, fontSize: 11),
                        ),
                        const SizedBox(height: 10),
                        if (widget.currentRole == 'EDITOR')
                          ElevatedButton.icon(
                            onPressed: _isUploadingEditedDraft ? null : _uploadEditedVideoInWatchParty,
                            icon: _isUploadingEditedDraft
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                  )
                                : const Icon(Icons.upload_file_rounded, size: 15),
                            label: Text(
                              _isUploadingEditedDraft ? 'Uploading...' : 'Upload Edited Video',
                              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF9F1239),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        if (rawStream.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(() => _previewRawClip = true),
                            style: TextButton.styleFrom(
                              foregroundColor: const Color(0xFFFFEDD5),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            child: const Text('Preview Raw Footage Instead', style: TextStyle(fontSize: 11)),
                          ),
                      ],
                    ),
                  );
              },
            ),
          ),

          // Live Watch Party Source Badge (Top-left)
          Positioned(
            top: 10,
            left: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: (hasEditedDraft && !showingRaw)
                      ? Colors.greenAccent.withValues(alpha: 0.45)
                      : Colors.orangeAccent.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: (hasEditedDraft && !showingRaw) ? Colors.greenAccent : Colors.orangeAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    (hasEditedDraft && !showingRaw)
                        ? 'EDITED DRAFT'
                        : (showingRaw ? 'RAW FOOTAGE' : 'SYNC READY'),
                    style: TextStyle(
                      color: (hasEditedDraft && !showingRaw) ? Colors.greenAccent : Colors.orangeAccent,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          // Top-right quick Upload Cut / Toggle Raw-Draft controls
          Positioned(
            top: 10,
            right: 12,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showingRaw && rawStream.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _previewRawClip = false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Text(
                        hasEditedDraft ? 'Switch to Edited' : 'Close Raw',
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  )
                else if (hasEditedDraft && rawStream.isNotEmpty)
                  GestureDetector(
                    onTap: () => setState(() => _previewRawClip = true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: const Text(
                        'Compare Raw',
                        style: TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                if (widget.currentRole == 'EDITOR' && hasEditedDraft) ...[
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: _isUploadingEditedDraft ? null : _uploadEditedVideoInWatchParty,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF9F1239),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        _isUploadingEditedDraft ? 'Uploading...' : 'Upload v2',
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Floating Reaction Particles
          ..._reactions.map((r) {
            final elapsedMs = DateTime.now().difference(r.createdAt).inMilliseconds.clamp(0, 1800);
            return Positioned(
              bottom: 60 + (elapsedMs * 0.08),
              left: (isDesktop ? 320.0 : MediaQuery.of(context).size.width) * r.xRatio,
              child: Text(r.emoji, style: const TextStyle(fontSize: 32)),
            );
          }),

          // Bottom Timeline Scrubber with Voice Note Pin markers
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              color: Colors.black.withValues(alpha: 0.8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                          activeTrackColor: const Color(0xFFBE123C),
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          value: _currentSecond.toDouble(),
                          min: 0,
                          max: _totalSeconds.toDouble(),
                          onChanged: (val) => _scrubTo(val.toInt()),
                        ),
                      ),
                      // Pinned Voice Note Indicators on Slider
                      ..._voiceNotes.map((vn) {
                        final sec = vn['timestampSecond'] as int;
                        final ratio = sec / _totalSeconds;
                        return Positioned(
                          left: ratio * (MediaQuery.of(context).size.width * (isDesktop ? 0.55 : 0.85)) + 12,
                          child: GestureDetector(
                            onTap: () => _toggleVoiceNotePlay(vn),
                            child: Container(
                              padding: const EdgeInsets.all(2.5),
                              decoration: BoxDecoration(
                                color: vn['isResolved'] == true ? Colors.green : const Color(0xFFF59E0B),
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 1.5),
                              ),
                              child: const Icon(Icons.mic, color: Colors.black, size: 8),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(formatTimecode(_currentSecond), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                      Row(
                        children: [
                          const Icon(Icons.push_pin_rounded, color: Color(0xFFF59E0B), size: 12),
                          const SizedBox(width: 4),
                          Text('${_voiceNotes.length} pinned voice notes', style: const TextStyle(color: Colors.white54, fontSize: 10)),
                        ],
                      ),
                      Text(formatTimecode(_totalSeconds), style: const TextStyle(color: Colors.white54, fontSize: 11)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReactionBar({required bool isDesktop}) {
    final emojis = [
      {'emoji': '🔥', 'label': 'Fire'},
      {'emoji': '👏', 'label': 'Perfect'},
      {'emoji': '✂️', 'label': 'Cut Here'},
      {'emoji': '⚡', 'label': 'Transition'},
      {'emoji': '🎨', 'label': 'Color'},
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDesktop ? const Color(0xFF1E293B) : Colors.white,
        border: isDesktop ? null : const Border(bottom: BorderSide(color: Color(0xFFE0D5C5))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: emojis.map((item) {
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InkWell(
                onTap: () => _triggerReaction(item['emoji']!),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: isDesktop ? Colors.white.withValues(alpha: 0.08) : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: isDesktop ? Colors.white12 : const Color(0xFFE0D5C5)),
                  ),
                  child: Row(
                    children: [
                      Text(item['emoji']!, style: const TextStyle(fontSize: 15)),
                      const SizedBox(width: 4),
                      Text(
                        item['label']!,
                        style: TextStyle(
                          color: isDesktop ? Colors.white70 : const Color(0xFF475569),
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildCollabHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFDF9),
        border: Border(bottom: BorderSide(color: Color(0xFFE7DFD8))),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => setState(() => _activeCollabTab = 0),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                decoration: BoxDecoration(
                  color: _activeCollabTab == 0 ? const Color(0xFF881337) : const Color(0xFFF6F1EC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.mic_external_on_rounded,
                      color: _activeCollabTab == 0 ? Colors.white : const Color(0xFF6E5D53),
                      size: 15,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Voice Notes (${_voiceNotes.length})',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _activeCollabTab == 0 ? Colors.white : const Color(0xFF241914),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () {
                setState(() => _activeCollabTab = 1);
                _scrollChatToBottom();
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                decoration: BoxDecoration(
                  color: _activeCollabTab == 1 ? const Color(0xFF881337) : const Color(0xFFF6F1EC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.chat_bubble_rounded,
                      color: _activeCollabTab == 1 ? Colors.white : const Color(0xFF6E5D53),
                      size: 15,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Live Chat (${_chatMessages.length})',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _activeCollabTab == 1 ? Colors.white : const Color(0xFF241914),
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      color: Colors.white,
      child: Row(
        children: [
          _buildFilterChip('ALL', 'All (${_voiceNotes.length})'),
          const SizedBox(width: 8),
          _buildFilterChip('PENDING', 'Pending (${_voiceNotes.where((v) => v['isResolved'] != true).length})'),
          const SizedBox(width: 8),
          _buildFilterChip('RESOLVED', 'Resolved (${_voiceNotes.where((v) => v['isResolved'] == true).length})'),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String filterKey, String label) {
    final isSelected = _voiceNoteFilter == filterKey;
    return InkWell(
      onTap: () => setState(() => _voiceNoteFilter = filterKey),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFD95D24) : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.white : const Color(0xFF6E5D53),
            fontSize: 10,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildVoiceNotesList() {
    final list = _filteredVoiceNotes;
    if (list.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.mic_none_rounded, color: Colors.grey.shade300, size: 44),
            const SizedBox(height: 8),
            const Text('No voice notes in this filter.', style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: list.length,
      itemBuilder: (ctx, idx) => _buildVoiceNoteCard(list[idx]),
    );
  }

  Widget _buildVoiceNoteCard(Map<String, dynamic> vn) {
    final isPlayingThis = _currentlyPlayingVoiceNoteId == vn['id'];
    final isResolved = vn['isResolved'] == true;
    final waveform = (vn['waveform'] as List<int>?) ?? [10, 15, 20, 15, 10];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isResolved ? const Color(0xFFF8FAFC) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isResolved ? const Color(0xFFE0D5C5) : (isPlayingThis ? const Color(0xFFD95D24) : const Color(0xFFE0D5C5)),
          width: isPlayingThis ? 1.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  // Timecode Tag
                  InkWell(
                    onTap: () => _scrubTo(vn['timestampSecond']),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF3C7),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.timer_rounded, color: Color(0xFFD97706), size: 12),
                          const SizedBox(width: 4),
                          Text(vn['timecodeFormatted'] ?? '00:00', style: const TextStyle(color: Color(0xFFB45309), fontSize: 11, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(vn['speakerName'] ?? 'Client', style: const TextStyle(color: Color(0xFF241914), fontSize: 12, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                      color: (vn['speakerRole'] == 'CLIENT' ? Colors.pink.shade50 : Colors.blue.shade50),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      vn['speakerRole'] ?? 'CLIENT',
                      style: TextStyle(color: vn['speakerRole'] == 'CLIENT' ? Colors.pink.shade700 : Colors.blue.shade700, fontSize: 9, fontWeight: FontWeight.bold),
                    ),
                  ),
                  if ((vn['audioVoiceUrl'] ?? '').toString().trim().isNotEmpty) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFE4E6),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'REAL AUDIO',
                        style: TextStyle(color: Color(0xFF881337), fontSize: 8.5, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ],
              ),
              // Resolved Checkbox
              IconButton(
                iconSize: 20,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                icon: Icon(
                  isResolved ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: isResolved ? const Color(0xFF881337) : const Color(0xFF94A3B8),
                ),
                tooltip: isResolved ? 'Mark Unresolved' : 'Mark Resolved',
                onPressed: () => _toggleResolved(vn),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Audio Capsule Player
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF6F1EC),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                IconButton(
                  iconSize: 24,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                    isPlayingThis ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
                    color: const Color(0xFF881337),
                  ),
                  onPressed: () => _toggleVoiceNotePlay(vn),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: waveform.map((height) {
                      final animatedHeight = isPlayingThis ? height * (0.8 + Random().nextDouble() * 0.4) : height.toDouble();
                      return Container(
                        width: 3.5,
                        height: animatedHeight,
                        decoration: BoxDecoration(
                          color: isPlayingThis ? const Color(0xFF9F1239) : const Color(0xFF94A3B8),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  isPlayingThis ? '${(_voicePlaybackProgress / 1000).toStringAsFixed(1)}s' : '${vn['durationSeconds']}s',
                  style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 10, fontWeight: FontWeight.bold),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),

          // Transcription Callout
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF6F1EC),
              borderRadius: BorderRadius.circular(6),
              border: const Border(left: BorderSide(color: Color(0xFF881337), width: 3)),
            ),
            child: Text(
              vn['transcription'] ?? 'Voice feedback snippet',
              style: TextStyle(
                color: isResolved ? const Color(0xFF94A3B8) : const Color(0xFF334155),
                fontSize: 11,
                fontStyle: FontStyle.italic,
                decoration: isResolved ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveChatList() {
    if (_chatMessages.isEmpty) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFFCBD5E1), size: 40),
            SizedBox(height: 8),
            Text('Start live chat with client / editor here.', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 12)),
          ],
        ),
      );
    }

    return ListView.builder(
      controller: _chatScrollController,
      padding: const EdgeInsets.all(12),
      itemCount: _chatMessages.length,
      itemBuilder: (_, idx) {
        final msg = _chatMessages[idx];
        final isEditorMsg = msg['senderType'] == 'EDITOR';
        final isMe = (widget.currentRole == 'EDITOR' && isEditorMsg) || (widget.currentRole != 'EDITOR' && !isEditorMsg);
        final sender = (msg['senderName'] ?? (isEditorMsg ? 'Editor' : 'Client')).toString();
        final text = (msg['messageText'] ?? '').toString();

        return Align(
          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            constraints: const BoxConstraints(maxWidth: 280),
            decoration: BoxDecoration(
              color: isMe ? const Color(0xFF881337) : const Color(0xFFF6F1EC),
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(14),
                topRight: const Radius.circular(14),
                bottomLeft: Radius.circular(isMe ? 14 : 4),
                bottomRight: Radius.circular(isMe ? 4 : 14),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$sender • ${isEditorMsg ? 'EDITOR' : 'CLIENT'}',
                  style: TextStyle(
                    color: isMe ? const Color(0xFFFFE4E6) : const Color(0xFF881337),
                    fontSize: 9.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  text,
                  style: TextStyle(
                    color: isMe ? Colors.white : const Color(0xFF241914),
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBottomChatBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: const BoxDecoration(
        color: Color(0xFFFAF6F0),
        border: Border(top: BorderSide(color: Color(0xFFE0D5C5))),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFE0D5C5)),
                ),
                child: TextField(
                  controller: _chatController,
                  onSubmitted: (_) => _sendLiveChatMessage(),
                  style: const TextStyle(color: Color(0xFF241914), fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Message live in Watch Party...',
                    hintStyle: TextStyle(color: Color(0xFF9C8B7E), fontSize: 12.5),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: _sendLiveChatMessage,
              borderRadius: BorderRadius.circular(22),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Color(0xFF881337),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomRecordingBar({required bool isDesktop}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: const BoxDecoration(
        color: Color(0xFFFFFDF9),
        border: Border(top: BorderSide(color: Color(0xFFE7DFD8))),
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFF6F1EC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('PIN AT', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 8, fontWeight: FontWeight.bold)),
                  Text(formatTimecode(_currentSecond), style: const TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.bold)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _isRecordingVoiceNote
                  ? ElevatedButton.icon(
                      onPressed: () => _stopRecordingVoiceNote(save: true),
                      icon: const Icon(Icons.stop_circle_rounded, color: Colors.white, size: 18),
                      label: Text('Stop & Pin ($_recordingSeconds s)', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFBE123C),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    )
                  : ElevatedButton.icon(
                      onPressed: _startRecordingVoiceNote,
                      icon: const Icon(Icons.mic_rounded, color: Colors.white, size: 18),
                      label: const Text('Hold / Tap to Record Voice Note', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF881337),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  String formatTimecode(int totalSeconds) {
    final mins = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }
}

class _ReactionParticle {
  final String id;
  final String emoji;
  final double xRatio;
  final DateTime createdAt = DateTime.now();

  _ReactionParticle({required this.id, required this.emoji, required this.xRatio});

  bool get isExpired => DateTime.now().difference(createdAt).inMilliseconds > 1600;
}
