import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'order_chat_screen.dart';
import 'wallet_payouts_screen.dart';
import 'timecode_revision_dialog.dart';
import 'notification_drawer.dart';
import 'before_after_player_screen.dart';
import 'live_sync_review_room_screen.dart';
import 'editor_analytics_screen.dart';
import 'creator_tier_perks_screen.dart';
import 'editor_profile_screen.dart';
import 'editor_kyc_screen.dart';
import 'client_chats_inbox_screen.dart';
import 'web_download_helper.dart';
import 'player/video_player_widget.dart';
import 'upload/web_upload_helper.dart';
import 'services/audio_voice_service.dart';
import 'services/realtime_ws_service.dart';
import 'config/api_config.dart';

class EditorDashboardScreen extends StatefulWidget {
  final String editorName;
  final String editorEmail;
  const EditorDashboardScreen({super.key, required this.editorName, this.editorEmail = ''});

  @override
  State<EditorDashboardScreen> createState() => _EditorDashboardScreenState();
}

class _EditorDashboardScreenState extends State<EditorDashboardScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  bool _isOnDuty = false;
  bool _isPickingMedia = false;
  bool _isLoading = true;
  String? _backendError;
  List<Map<String, dynamic>> _editorOrders = [];
  List<Map<String, dynamic>> _marketplaceQueue = [];
  List<Map<String, dynamic>> _expiredDispatches = [];
  List<Map<String, dynamic>> _payoutHistory = [];
  Map<String, dynamic>? _editorProfile;
  Map<String, dynamic>? _editorWallet;
  Map<String, dynamic>? _incomingAlert;
  Map<String, Map<String, dynamic>> _liveRoomStates = {};
  int _alertCountdown = 45;
  Timer? _countdownTimer;
  Timer? _pollingTimer;
  late final RealtimeWsService _ws;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  String? _playingVoiceOrderNum;
  int _selectedNavTab = 0; // 0 = Home, 1 = Orders Hub, 2 = Live Room

  late TabController _tabController;

  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  final List<AppNotificationItem> _notifications = [];

  int get _unreadNotificationCount => _notifications.where((n) => !n.isRead).length;

  void _rebuildNotifications() {
    final List<AppNotificationItem> items = [];

    for (final ord in _editorOrders) {
      final st = (ord['status'] ?? '').toString();
      final ordNum = (ord['orderNumber'] ?? '').toString();
      if (st == 'REVISION_REQUESTED') {
        items.add(AppNotificationItem(
          id: 'rev-$ordNum',
          title: 'Revision Notes on #$ordNum',
          message: (ord['revisionNotes'] ?? 'Client requested revisions').toString(),
          time: 'Action Needed',
          type: 'REVISION',
          orderNumber: ordNum,
        ));
      }
    }

    for (final q in _marketplaceQueue) {
      final ordNum = (q['orderNumber'] ?? '').toString();
      final cat = (q['categoryName'] ?? 'Reel').toString();
      final price = (q['totalPrice'] is num) ? (q['totalPrice'] as num).toInt() : 0;
      items.add(AppNotificationItem(
        id: 'queue-$ordNum',
        title: 'Order #$ordNum Waiting in Queue',
        message: 'â‚¹$price â€¢ $cat ready to claim in Marketplace.',
        time: 'Live Queue',
        type: 'ORDER',
        orderNumber: ordNum,
      ));
    }

    for (final p in _payoutHistory.take(3)) {
      final amt = (p['amount'] is num) ? (p['amount'] as num).toInt() : 0;
      final upi = (p['upiId'] ?? 'UPI').toString();
      final ref = (p['bankReference'] ?? p['transactionRef'] ?? '').toString();
      items.add(AppNotificationItem(
        id: 'pay-$ref',
        title: 'Payout Settled (â‚¹$amt)',
        message: 'Transferred to $upi â€¢ Ref: $ref',
        time: 'Settled',
        type: 'PAYOUT',
      ));
    }

    for (final exp in _expiredDispatches.take(5)) {
      final ordNum = (exp['orderNumber'] ?? '').toString();
      final cat = (exp['categoryName'] ?? 'Reel').toString();
      items.add(AppNotificationItem(
        id: 'exp-$ordNum',
        title: 'Request Expired (#$ordNum)',
        message: '$cat timed out after 3 mins without response.',
        time: 'Expired (3m)',
        type: 'ORDER',
        orderNumber: ordNum,
      ));
    }

    _notifications
      ..clear()
      ..addAll(items);
  }

  void _openWalletPayouts(double totalEarnings, List<Map<String, dynamic>> completedOrders) {
    setState(() => _selectedNavTab = 3);
  }

  
  void _openLiveSyncRoom(Map<String, dynamic> order) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LiveSyncReviewRoomScreen(
          order: order,
          currentRole: 'EDITOR',
          currentUserName: widget.editorName,
        ),
      ),
    );
  }

  void _openBeforeAfterDiff(Map<String, dynamic> order) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => BeforeAfterPlayerScreen(order: order)),
    );
  }

  void _openAnalyticsScreen(double totalEarnings) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EditorAnalyticsScreen(
          editorName: widget.editorName,
          currentEarnings: totalEarnings,
        ),
      ),
    );
  }

  void _openTierPerksScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreatorTierPerksScreen(
          editorName: widget.editorName,
          currentTier: _editorProfile?['badge'] ?? 'PRO',
          rating: (_editorProfile?['rating'] is num) ? (_editorProfile!['rating'] as num).toDouble() : 4.95,
        ),
      ),
    );
  }

  void _openTimecodeRevisionHub(Map<String, dynamic> order) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TimecodeRevisionDialog(
        order: order,
        onSubmitted: () => _fetchAllData(),
      ),
    );
  }

  void _handleNotificationTap(AppNotificationItem item) {
    Navigator.of(context).maybePop();
    if (item.type == 'REVISION' && item.orderNumber != null) {
      final matches = _editorOrders.where((o) => o['orderNumber']?.toString() == item.orderNumber).toList();
      if (matches.isNotEmpty) {
        _openTimecodeRevisionHub(matches.first);
      }
    } else if (item.type == 'PAYOUT') {
      final completedOrders = _editorOrders.where((o) => o['status'] == 'COMPLETED').toList();
      double gross = 0;
      for (final o in completedOrders) {
        gross += (o['totalPrice'] is num) ? (o['totalPrice'] as num).toDouble() : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0);
      }
      double withdrawn = 0;
      for (final p in _payoutHistory) {
        withdrawn += (p['amount'] is num) ? (p['amount'] as num).toDouble() : (double.tryParse(p['amount']?.toString() ?? '0') ?? 0);
      }
      _openWalletPayouts((gross - withdrawn).clamp(0.0, double.infinity), completedOrders);
    } else if (item.type == 'ORDER') {
      setState(() => _selectedNavTab = 1);
      _tabController.animateTo(1);
    } else if (item.type == 'SYSTEM') {
      _openTierPerksScreen();
    }
  }

  final TextEditingController _draftUrlController = TextEditingController();
  final TextEditingController _deliveryNotesController = TextEditingController();
  late final TextEditingController _upiIdController = TextEditingController(
    text: '${widget.editorName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}@upi',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tabController = TabController(length: 4, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _fetchAllData();
    _ws = RealtimeWsService(
      orderNumber: 'GLOBAL',
      role: 'EDITOR',
      editorName: widget.editorName,
    );
    _wsSub = _ws.events.listen((event) {
      if (!mounted) return;
      final type = event['type']?.toString() ?? '';
      if (type == 'ORDER_UPDATED') {
        _fetchAllData();
      }
    });
    _ws.connect();
    _pollingTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted) {
        if (_isOnDuty) {
          _sendHeartbeat();
        }
        _fetchAllData();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_isPickingMedia) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (_isOnDuty) {
        _goOfflineSilently();
      }
    } else if (state == AppLifecycleState.resumed) {
      _fetchAllData();
    }
  }

  Future<void> _goOfflineSilently() async {
    if (mounted) {
      setState(() => _isOnDuty = false);
    } else {
      _isOnDuty = false;
    }
    try {
      await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}/duty'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'isOnDuty': false}),
          )
          .timeout(const Duration(seconds: 3));
    } catch (_) {}
  }

  Future<void> _sendHeartbeat() async {
    if (!_isOnDuty) return;
    try {
      await http
          .put(Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}/heartbeat'))
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    _countdownTimer?.cancel();
    _pollingTimer?.cancel();
    _wsSub?.cancel();
    _ws.dispose();
    _draftUrlController.dispose();
    _deliveryNotesController.dispose();
    _upiIdController.dispose();
    AudioVoiceService.stop();
    super.dispose();
  }

  void _toggleOrderVoiceInstruction(
    String orderNum,
    String voiceUrl, {
    VoidCallback? onStateChanged,
  }) {
    if (_playingVoiceOrderNum == orderNum) {
      AudioVoiceService.stop();
      setState(() => _playingVoiceOrderNum = null);
      onStateChanged?.call();
      return;
    }

    setState(() => _playingVoiceOrderNum = orderNum);
    onStateChanged?.call();
    AudioVoiceService.speakOrPlay(
      text: '',
      audioUrl: voiceUrl,
      onEnded: () {
        if (mounted) {
          setState(() => _playingVoiceOrderNum = null);
          onStateChanged?.call();
        }
      },
    );
  }

  Widget _buildVoiceInstructionBar(
    Map<String, dynamic> order, {
    VoidCallback? onStateChanged,
  }) {
    final voiceUrl = (order['voiceInstructionUrl'] ?? '').toString().trim();
    if (voiceUrl.isEmpty) return const SizedBox.shrink();

    final orderNum = (order['orderNumber'] ?? '').toString();
    final voiceDur = (order['voiceInstructionDurationSeconds'] is num)
        ? (order['voiceInstructionDurationSeconds'] as num).toInt()
        : 0;
    final isPlaying = _playingVoiceOrderNum == orderNum;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: isPlaying ? const Color(0xFFFFE4E6) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isPlaying ? const Color(0xFF881337) : const Color(0xFF9F1239).withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => _toggleOrderVoiceInstruction(
              orderNum,
              voiceUrl,
              onStateChanged: onStateChanged,
            ),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: isPlaying ? const Color(0xFF881337) : const Color(0xFF9F1239),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isPlaying ? Icons.stop_rounded : Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isPlaying ? 'Stop' : 'Play Voice',
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isPlaying
                  ? 'Playing client voice instructions...'
                  : 'Client Voice Brief${voiceDur > 0 ? ' (${voiceDur}s)' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: isPlaying ? const Color(0xFF881337) : const Color(0xFF241914),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const Icon(Icons.graphic_eq_rounded, size: 16, color: Color(0xFF9F1239)),
        ],
      ),
    );
  }

  Future<void> _fetchAllData() async {
    try {
      final encodedName = Uri.encodeComponent(widget.editorName);
      final editorRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/editor/$encodedName'))
          .timeout(const Duration(seconds: 6));
      final allRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders'))
          .timeout(const Duration(seconds: 6));
      final profileRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors/name/$encodedName'))
          .timeout(const Duration(seconds: 6));
      final payoutsRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/payouts/editor/$encodedName'))
          .timeout(const Duration(seconds: 6));
      Map<String, dynamic>? editorWalletData;
      try {
        final wRes = await http
            .get(Uri.parse('${ApiConfig.baseUrl}/api/wallet/editor/$encodedName'))
            .timeout(const Duration(seconds: 5));
        if (wRes.statusCode == 200) {
          editorWalletData = Map<String, dynamic>.from(jsonDecode(wRes.body));
        }
      } catch (_) {}

      if (editorRes.statusCode == 200 && allRes.statusCode == 200) {
        final List<dynamic> myData = jsonDecode(editorRes.body);
        final List<dynamic> allData = jsonDecode(allRes.body);

        Map<String, dynamic>? profile;
        if (profileRes.statusCode == 200) {
          profile = jsonDecode(profileRes.body);
        }

        List<Map<String, dynamic>> payouts = [];
        if (payoutsRes.statusCode == 200) {
          final List<dynamic> pData = jsonDecode(payoutsRes.body);
          payouts = pData.map((e) => Map<String, dynamic>.from(e)).toList();
        }

        final activeOrders = myData
            .map((e) => Map<String, dynamic>.from(e))
            .where((o) => o['status'] == 'IN_PROGRESS' || o['status'] == 'DRAFT_SUBMITTED' || o['status'] == 'REVISION_REQUESTED')
            .toList();
        final Map<String, Map<String, dynamic>> roomMap = {};
        for (final ao in activeOrders) {
          final ordNo = (ao['orderNumber'] ?? '').toString();
          if (ordNo.isEmpty) continue;
          try {
            final rRes = await http
                .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$ordNo/sync-room'))
                .timeout(const Duration(seconds: 3));
            if (rRes.statusCode == 200) {
              roomMap[ordNo] = Map<String, dynamic>.from(jsonDecode(rRes.body));
            }
          } catch (_) {}
        }

        if (mounted) {
          final allMapped = allData.map((e) => Map<String, dynamic>.from(e)).toList();
          final meLower = widget.editorName.trim().toLowerCase();
          bool isDeclinedByMe(Map<String, dynamic> o) {
            if ((o['expiredEditorName'] ?? '').toString().trim().toLowerCase() == meLower) return true;
            final dec = (o['declinedEditors'] ?? '').toString();
            if (dec.trim().isEmpty) return false;
            return dec.split(',').any((s) => s.trim().toLowerCase() == meLower);
          }

          final expiredForMe = allMapped
              .where((o) =>
                  o['status'] == 'MATCHING' &&
                  (o['expiredEditorName'] ?? '').toString().trim().toLowerCase() == meLower)
              .toList();
          final queueList = allMapped
              .where((o) =>
                  (o['status'] == 'MATCHING' && !isDeclinedByMe(o)) ||
                  o['status'] == 'PENDING_MATCH' ||
                  (o['status'] == 'ASSIGNED' && o['assignedEditorName'] == widget.editorName))
              .toList();

          final prevAlertOrderNum = _incomingAlert?['orderNumber']?.toString();
          bool alertExpiredOnServer = false;
          if (prevAlertOrderNum != null) {
            final stillUrgent = queueList.any(
              (o) =>
                  o['orderNumber']?.toString() == prevAlertOrderNum &&
                  (o['status'] == 'ASSIGNED' || (o['status'] == 'MATCHING' && o['assignmentExpiresAt'] != null)),
            );
            if (!stillUrgent) {
              alertExpiredOnServer = true;
              _countdownTimer?.cancel();
            }
          }

          setState(() {
            _editorOrders = myData.map((e) => Map<String, dynamic>.from(e)).toList();
            _liveRoomStates = roomMap;
            _marketplaceQueue = queueList;
            _expiredDispatches = expiredForMe;
            if (alertExpiredOnServer) {
              _incomingAlert = null;
            }
            _payoutHistory = payouts;
            if (editorWalletData != null) {
              _editorWallet = editorWalletData;
            }
            if (profile != null) {
              _editorProfile = profile;
              _isOnDuty = profile['isOnline'] == true && (profile['status'] ?? 'OFFLINE').toString().toUpperCase() != 'OFFLINE';
            }
            _rebuildNotifications();
            _backendError = null;
            _isLoading = false;

            final urgent = _marketplaceQueue
                .where((o) =>
                    (o['status'] == 'ASSIGNED' && o['assignedEditorName'] == widget.editorName) ||
                    (o['status'] == 'MATCHING' && o['assignmentExpiresAt'] != null))
                .toList();
            urgent.sort((a, b) => (a['status'] == 'ASSIGNED' ? 0 : 1).compareTo(b['status'] == 'ASSIGNED' ? 0 : 1));
            if (urgent.isNotEmpty && _incomingAlert == null && _isOnDuty) {
              _triggerIncomingAlert(urgent.first);
            }
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _backendError = 'Backend error (HTTP ${editorRes.statusCode}). Tap Retry.';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _backendError = 'Cannot connect to backend (localhost:8080). Ensure server is running.';
        });
      }
    }
  }

  Future<void> _toggleDuty(bool val) async {
    final kycStatus = (_editorProfile?['kycStatus'] ?? 'APPROVED').toString().toUpperCase();
    if (val && kycStatus != 'APPROVED') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF881337),
            content: Text('Complete KYC & Admin Verification before going On Duty.'),
          ),
        );
      }
      return;
    }
    setState(() => _isOnDuty = val);
    try {
      final res = await http.put(
        Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}/duty'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'isOnDuty': val}),
      );
      if (res.statusCode == 403) {
        if (mounted) {
          setState(() => _isOnDuty = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('Admin KYC verification is required before going online.'),
            ),
          );
        }
        _fetchAllData();
        return;
      }
      if (val) {
        await _sendHeartbeat();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: val ? const Color(0xFF15803D) : const Color(0xFF475569),
            content: Text(
              val
                  ? 'You are now ON DUTY! Live briefs will arrive automatically.'
                  : 'You are now OFFLINE. Switch ON DUTY anytime to receive orders.',
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      _fetchAllData();
    } catch (_) {}
  }

  void _triggerIncomingAlert(Map<String, dynamic> order) {
    int initialSeconds = 180;
    final expRaw = order['assignmentExpiresAt']?.toString();
    final expDt = expRaw != null && expRaw.isNotEmpty ? DateTime.tryParse(expRaw) : null;
    if (expDt != null) {
      final diff = expDt.difference(DateTime.now()).inSeconds;
      initialSeconds = diff > 0 ? diff : 0;
    }

    if (initialSeconds <= 0) {
      _fetchAllData();
      return;
    }

    setState(() {
      _incomingAlert = order;
      _alertCountdown = initialSeconds;
    });

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_alertCountdown > 1) {
        setState(() => _alertCountdown--);
      } else {
        timer.cancel();
        final expOrderNum = order['orderNumber']?.toString() ?? '';
        setState(() {
          _alertCountdown = 0;
          _incomingAlert = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFB45309),
            content: Text('Order #$expOrderNum request expired (no response in 3 mins).'),
          ),
        );
        _fetchAllData();
      }
    });
  }

  Future<void> _acceptOrder(String orderNum) async {
    _countdownTimer?.cancel();
    setState(() => _incomingAlert = null);

    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/accept?editorName=${Uri.encodeComponent(widget.editorName)}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'editorName': widget.editorName}),
      );
      if (mounted) {
        if (res.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF10B981),
              content: Text('Order #$orderNum accepted! Added to Active Studio.'),
            ),
          );
          await _fetchAllData();
          if (mounted) setState(() => _selectedNavTab = 1);
          _tabController.animateTo(0);
        } else {
          String err = 'Order #$orderNum request expired or was reassigned.';
          try {
            final parsed = jsonDecode(res.body);
            if (parsed['error'] != null) err = parsed['error'].toString();
          } catch (_) {}
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFB45309),
              content: Text(err),
            ),
          );
          await _fetchAllData();
        }
      }
    } catch (_) {}
  }

  Future<void> _rejectOrder(String orderNum) async {
    _countdownTimer?.cancel();
    setState(() => _incomingAlert = null);

    try {
      await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/reject?editorName=${Uri.encodeComponent(widget.editorName)}'),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.red.shade700,
            content: Text('Order #$orderNum passed for other online editors.'),
          ),
        );
      }
      _fetchAllData();
    } catch (_) {}
  }

  // 1. In-App Real Video Player & Downloader Modal
  void _showAssetPreviewDialog(BuildContext context, Map<String, dynamic> order) {
    final filename = (order['mainVideoFilename'] ?? '').toString().trim();
    final draftUrl = (order['draftVideoUrl'] ?? '').toString().trim();
    final refUrl = (order['referenceUrl'] ?? '').toString().trim();
    final orderNum = (order['orderNumber'] ?? 'Unknown').toString();
    final duration = order['videoDurationSeconds'] ?? 0;

    final rawStreamUrl = filename.startsWith('http')
        ? filename
        : (filename.isNotEmpty ? '${ApiConfig.baseUrl}/api/media/stream/$filename' : '');
    final rawDownloadUrl = filename.startsWith('http')
        ? filename
        : (filename.isNotEmpty ? '${ApiConfig.baseUrl}/api/media/download/$filename' : '');
    final resolvedDraftStreamUrl = draftUrl.contains('/api/media/download/')
        ? draftUrl.replaceFirst('/api/media/download/', '/api/media/stream/')
        : (draftUrl.startsWith('http') || draftUrl.isEmpty ? draftUrl : '${ApiConfig.baseUrl}$draftUrl');

    bool showDraft = resolvedDraftStreamUrl.isNotEmpty && rawStreamUrl.isEmpty;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF6F0),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final activeVideoUrl = showDraft ? resolvedDraftStreamUrl : rawStreamUrl;
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF9F1239).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.video_library_rounded, color: Color(0xFF9F1239), size: 20),
                          ),
                          const SizedBox(width: 10),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                showDraft ? 'Delivered Draft Clip' : 'Client Raw Footage',
                                style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 16),
                              ),
                              Text(
                                'Order #$orderNum â€¢ ${duration}s clip',
                                style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 11.5),
                              ),
                            ],
                          ),
                        ],
                      ),
                      IconButton(icon: const Icon(Icons.close, color: Color(0xFF6E5D53)), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  if (resolvedDraftStreamUrl.isNotEmpty && rawStreamUrl.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Raw Client Video'),
                          selected: !showDraft,
                          onSelected: (_) => setModalState(() => showDraft = false),
                          selectedColor: const Color(0xFFFFEDD5),
                          labelStyle: TextStyle(
                            color: !showDraft ? const Color(0xFFC2410C) : const Color(0xFF6E5D53),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Edited Draft'),
                          selected: showDraft,
                          onSelected: (_) => setModalState(() => showDraft = true),
                          selectedColor: const Color(0xFFDCFCE7),
                          labelStyle: TextStyle(
                            color: showDraft ? const Color(0xFF881337) : const Color(0xFF6E5D53),
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (activeVideoUrl.isNotEmpty)
                    LiveVideoPlayerWidget(
                      key: ValueKey(activeVideoUrl),
                      videoUrl: activeVideoUrl,
                      height: 230,
                    )
                  else
                    Container(
                      width: double.infinity,
                      height: 160,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFE7DC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE0D5C5)),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'No video file attached to this order.',
                        style: TextStyle(color: Color(0xFF6E5D53), fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  if (filename.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'File: $filename',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 11),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (rawDownloadUrl.isNotEmpty)
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              WebDownloadHelper.downloadUrl(
                                showDraft ? resolvedDraftStreamUrl : rawDownloadUrl,
                                filename.isNotEmpty ? filename : 'order_${orderNum}_video.mp4',
                              );
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFF9F1239),
                                  content: Text('Downloading "$filename"...'),
                                ),
                              );
                            },
                            icon: const Icon(Icons.download_rounded, size: 16, color: Color(0xFF9F1239)),
                            label: const Text('Download .mp4', style: TextStyle(color: Color(0xFF9F1239), fontSize: 12, fontWeight: FontWeight.bold)),
                            style: OutlinedButton.styleFrom(
                              side: const BorderSide(color: Color(0xFF9F1239)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                      if (rawDownloadUrl.isNotEmpty) const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            final bundleText = '''==================================================
EDITGO STUDIO ASSET BRIEF: ORDER #$orderNum
==================================================
Order Category: ${order['categoryName'] ?? ''}
Client Instructions: ${order['instructions'] ?? ''}
Raw Video: $filename
Raw Video Stream URL: $rawStreamUrl
Raw Video Download URL: $rawDownloadUrl
Reference Video: ${refUrl.isNotEmpty ? refUrl : 'None'}
Duration: ${duration}s
Status: ${order['status'] ?? ''}
==================================================''';
                            WebDownloadHelper.downloadTextFile(
                              bundleText,
                              'EditGo_Order_${orderNum}_Brief.txt',
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                backgroundColor: Colors.green,
                                content: Text('Order brief exported to Downloads!'),
                              ),
                            );
                          },
                          icon: const Icon(Icons.description_outlined, size: 16, color: Color(0xFFFAF6F0)),
                          label: const Text('Export Brief (.txt)', style: TextStyle(color: Color(0xFFFAF6F0), fontSize: 12, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF9F1239),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            elevation: 0,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (refUrl.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showReferenceSheet(context, refUrl);
                        },
                        icon: const Icon(Icons.video_collection_outlined, size: 16, color: Color(0xFF241914)),
                        label: const Text('Open Client Reference Video / Link', style: TextStyle(color: Color(0xFF241914), fontSize: 12, fontWeight: FontWeight.w600)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFFE0D5C5)),
                          backgroundColor: const Color(0xFFF3ECE2),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  // 2. Real Backend UPI Withdrawal with Live Postgres Persistence
  void showWithdrawalDialogModal(BuildContext context, double balance) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF6F0),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            top: 24,
            left: 20,
            right: 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: const Color(0xFF9F1239).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF9F1239), size: 20),
                      ),
                      const SizedBox(width: 10),
                      const Text('Instant UPI Payout', style: TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 17)),
                    ],
                  ),
                  IconButton(icon: const Icon(Icons.close, color: Color(0xFF6E5D53)), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF9F1239), Color(0xFFB45309)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('AVAILABLE WITHDRAWABLE BALANCE', style: TextStyle(color: Color(0xFFFAF6F0), fontSize: 10, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text('â‚¹${balance.toInt()}', style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                      child: const Text('0% FEE', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('Recipient UPI Virtual Payment Address (VPA)', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 12, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              TextField(
                controller: _upiIdController,
                style: const TextStyle(color: Color(0xFF241914), fontSize: 13),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.qr_code_2_rounded, color: Color(0xFF9F1239), size: 20),
                  suffixIcon: const Icon(Icons.check_circle, color: Color(0xFF881337), size: 18),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE0D5C5))),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3ECE2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE0D5C5)),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Settlement Mode', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 11.5)),
                    Text('Direct Live UPI Settlement', style: TextStyle(color: Color(0xFF881337), fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      final res = await http.post(
                        Uri.parse('${ApiConfig.baseUrl}/api/payouts/withdraw'),
                        headers: {'Content-Type': 'application/json'},
                        body: jsonEncode({
                          'editorName': widget.editorName,
                          'amount': balance,
                          'upiId': _upiIdController.text,
                        }),
                      );
                      if (res.statusCode == 200) {
                        final data = jsonDecode(res.body);
                        messenger.showSnackBar(
                          SnackBar(
                            backgroundColor: const Color(0xFF10B981),
                            content: Text('ðŸŽ‰ Instant payout of â‚¹${balance.toInt()} SETTLED! Bank Ref: ${data['bankReference']} (Txn: ${data['transactionRef']})'),
                          ),
                        );
                      }
                    } catch (_) {}
                  },
                  icon: const Icon(Icons.flash_on, color: Colors.white, size: 18),
                  label: Text('Transfer â‚¹${balance.toInt()} to UPI Now', style: const TextStyle(color: Color(0xFFFAF6F0), fontWeight: FontWeight.bold, fontSize: 14)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF9F1239),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showReferenceSheet(BuildContext context, String rawRef) {
    final isUploadedFile = rawRef.contains('/api/media/download/') || rawRef.contains('/api/media/stream/');
    final fullUrl = rawRef.startsWith('http') ? rawRef : '${ApiConfig.baseUrl}$rawRef';
    final streamUrl = fullUrl.replaceFirst('/api/media/download/', '/api/media/stream/');
    final downloadUrl = fullUrl.replaceFirst('/api/media/stream/', '/api/media/download/');
    final fileName = isUploadedFile ? Uri.parse(fullUrl).pathSegments.last : 'reference_video.mp4';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF6F0),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(isUploadedFile ? Icons.video_file_rounded : Icons.link_rounded, color: const Color(0xFF9F1239)),
                    const SizedBox(width: 8),
                    Text(
                      isUploadedFile ? 'Client Uploaded Reference Video' : 'Client Reference Link',
                      style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 16),
                    ),
                  ],
                ),
                IconButton(icon: const Icon(Icons.close, color: Color(0xFF6E5D53)), onPressed: () => Navigator.pop(ctx)),
              ],
            ),
            const SizedBox(height: 12),
            if (isUploadedFile) ...[
              LiveVideoPlayerWidget(
                key: ValueKey('ref-$streamUrl'),
                videoUrl: streamUrl,
                height: 220,
              ),
              const SizedBox(height: 10),
            ],
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE5DDD3)),
              ),
              child: SelectableText(
                isUploadedFile ? fileName : rawRef,
                style: const TextStyle(color: Color(0xFF241914), fontSize: 13),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: isUploadedFile ? streamUrl : rawRef));
                      Navigator.pop(ctx);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Reference URL copied to clipboard!')),
                      );
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: const Text('Copy URL'),
                  ),
                ),
                if (isUploadedFile) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        WebDownloadHelper.downloadUrl(downloadUrl, fileName);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(backgroundColor: Colors.green, content: Text('Downloading $fileName...')),
                        );
                      },
                      icon: const Icon(Icons.download_rounded, size: 16, color: Colors.white),
                      label: const Text('Download Clip', style: TextStyle(color: Colors.white)),
                      style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF9F1239)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  // 4. Detailed Order Workspace Sheet with Live SLA Timer
  void _showOrderWorkspaceDialog(BuildContext context, Map<String, dynamic> order) {
    final orderNum = order['orderNumber'] ?? 'Unknown';
    final category = order['categoryName'] ?? 'Instagram Reel';
    final estMinutes = order['estimatedDeliveryMinutes'] ?? 25;
    final price = order['totalPrice'] ?? 280;
    final instructions = order['instructions'] ?? 'Follow client instructions';
    final status = order['status'] ?? 'UNKNOWN';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF6F0),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            top: 24,
            left: 20,
            right: 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.space_dashboard_rounded, color: Color(0xFF9F1239), size: 22),
                        const SizedBox(width: 8),
                        Text('Workspace: #$orderNum ($category)', style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                    IconButton(icon: const Icon(Icons.close, color: Color(0xFF6E5D53)), onPressed: () => Navigator.pop(ctx)),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF3ECE2),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE0D5C5)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: const Color(0xFF9F1239).withValues(alpha: 0.14), shape: BoxShape.circle),
                        child: const Icon(Icons.timer, color: Color(0xFF9F1239), size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('SLA TARGET', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 10, fontWeight: FontWeight.bold)),
                            const SizedBox(height: 2),
                            Text('$estMinutes:00 mins target', style: const TextStyle(color: Color(0xFF881337), fontSize: 15, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ),
                      Text('â‚¹$price', style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 20)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Client Creative Brief', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 11, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                StatefulBuilder(
                  builder: (_, setModalState) {
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE0D5C5)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(instructions, style: const TextStyle(color: Color(0xFF241914), fontSize: 13, height: 1.4)),
                          _buildVoiceInstructionBar(
                            order,
                            onStateChanged: () => setModalState(() {}),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          _showAssetPreviewDialog(context, order);
                        },
                        icon: const Icon(Icons.play_circle_outline, size: 16, color: Color(0xFF9F1239)),
                        label: const Text('Watch & Inspect Footage', style: TextStyle(color: Color(0xFF9F1239), fontSize: 12, fontWeight: FontWeight.bold)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF9F1239)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(ctx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => OrderChatScreen(
                                orderNumber: orderNum.toString(),
                                editorName: widget.editorName,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.chat_bubble_outline, size: 16, color: Colors.black),
                        label: const Text('Client Chat', style: TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Color(0xFF9F1239),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      _openLiveSyncRoom(order);
                    },
                    icon: const Icon(Icons.podcasts_rounded, size: 16, color: Colors.white),
                    label: const Text('ðŸ”´ Live Sync Review Room (Watch Party & Voice Notes)', style: TextStyle(color: Color(0xFFFAF6F0), fontSize: 12, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF9F1239),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                if (status == 'IN_PROGRESS')
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showDeliveryDialog(context, orderNum.toString());
                      },
                      icon: const Icon(Icons.send_rounded, size: 16, color: Colors.white),
                      label: const Text('Deliver Completed Draft', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // 5. Creator Tier Rewards & Progression Sheet (Live Backend Profile)
  void showTierRewardsDialogModal(BuildContext context) {
    final completedCount = (_editorProfile?['completedOrders'] is num)
        ? (_editorProfile!['completedOrders'] as num).toInt()
        : _editorOrders.where((o) => o['status'] == 'COMPLETED').length;
    final rating = _editorProfile?['rating'] ?? 5.0;
    final badge = _editorProfile?['badge'] ?? 'PRO';
    final progressRatio = (completedCount / 10).clamp(0.0, 1.0);
    final remainingForElite = (10 - completedCount).clamp(0, 10);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF6F0),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(8)),
                        child: const Icon(Icons.workspace_premium_rounded, color: Colors.amber, size: 22),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Creator Tier Status ($badge)', style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 17)),
                          const Text('EditGo Partner Growth Program', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 11)),
                        ],
                      ),
                    ],
                  ),
                  IconButton(icon: const Icon(Icons.close, color: Color(0xFF6E5D53)), onPressed: () => Navigator.pop(ctx)),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF9F1239), Color(0xFFB45309)],
                  ),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  children: [
                    const Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('CURRENT LEVEL', style: TextStyle(color: Color(0xFFFFEDD5), fontSize: 11, fontWeight: FontWeight.bold)),
                        Text('NEXT LEVEL', style: TextStyle(color: Color(0xFFFFEDD5), fontSize: 11)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('$badge CREATOR', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                        const Text('ELITE CREATOR', style: TextStyle(color: Color(0xFFFEF08A), fontSize: 15, fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progressRatio,
                        minHeight: 8,
                        backgroundColor: Colors.white24,
                        valueColor: const AlwaysStoppedAnimation(Color(0xFFFEF08A)),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('$completedCount completed / 10 required', style: const TextStyle(color: Colors.white, fontSize: 11)),
                        Text('$remainingForElite orders remaining', style: const TextStyle(color: Color(0xFFFEF08A), fontSize: 11, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const Text('ELITE TIER PERKS', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 11, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3ECE2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE0D5C5)),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.stars_rounded, color: Color(0xFFD97706), size: 18),
                        const SizedBox(width: 8),
                        Text('Lifetime Rating: $rating â˜…', style: const TextStyle(color: Color(0xFF241914), fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Icon(Icons.bolt_rounded, color: Color(0xFF9F1239), size: 18),
                        SizedBox(width: 8),
                        Text('Instant priority matching on incoming creator jobs', style: TextStyle(color: Color(0xFF241914), fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Icon(Icons.verified_rounded, color: Color(0xFF881337), size: 18),
                        SizedBox(width: 8),
                        Text('Verified Creator badge on live marketplace', style: TextStyle(color: Color(0xFF241914), fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _updateOrderProgress(String orderNum, int pct, {String? draftVideoUrl}) async {
    try {
      final res = await http.patch(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/progress'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'progressPercent': pct,
          if (draftVideoUrl != null && draftVideoUrl.trim().isNotEmpty) 'draftVideoUrl': draftVideoUrl.trim(),
        }),
      );
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: pct >= 75 ? const Color(0xFF15803D) : const Color(0xFF881337),
            content: Text(
              pct >= 75
                  ? '75%+ Preview Unlocked! Client notified & Watch Party open.'
                  : '$pct% milestone locked! Client notified & ETA reduced.',
            ),
          ),
        );
        _fetchAllData();
      } else if (res.statusCode == 409 && mounted) {
        String err = 'Step already completed and cannot be reversed.';
        try {
          final parsed = jsonDecode(res.body);
          if (parsed['error'] != null) err = parsed['error'].toString();
        } catch (_) {}
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFFB45309), content: Text(err)),
        );
        _fetchAllData();
      }
    } catch (_) {}
  }

  void _confirmMilestoneDialog(BuildContext context, Map<String, dynamic> order, int targetPct) {
    final orderNum = (order['orderNumber'] ?? '').toString();
    final int curPct = (order['editProgressPercent'] is num) ? (order['editProgressPercent'] as num).toInt() : 0;
    final int rawEta = (order['estimatedDeliveryMinutes'] is num) ? (order['estimatedDeliveryMinutes'] as num).toInt() : 18;
    final int curEta = rawEta < 1 ? 1 : rawEta;
    final double denom = (100.0 - curPct) < 1.0 ? 1.0 : (100.0 - curPct);
    final int rawNext = (curEta * ((100.0 - targetPct) / denom)).ceil();
    final int nextEta = rawNext < 1 ? 1 : rawNext;
    final String stepLabel = targetPct == 25 ? '25% Rough Cuts' : '50% Color & BGM';

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dlgCtx) => Dialog(
        backgroundColor: const Color(0xFFFFFDF9),
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFFBE123C), Color(0xFF881337)]),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(Icons.task_alt_rounded, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Confirm $stepLabel?', style: const TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w900, fontSize: 16)),
                          Text('Order #$orderNum', style: const TextStyle(color: Color(0xFF881337), fontWeight: FontWeight.w700, fontSize: 11.5)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6F1EC),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFE7DFD8)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('â€¢ ETA updates: ${curEta}m â†’ ~${nextEta}m remaining', style: const TextStyle(color: Color(0xFF1F1619), fontSize: 12, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      const Text('â€¢ Client receives live progress notification', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      const Text('â€¢ Locked permanently (cannot be reversed)', style: TextStyle(color: Color(0xFFB91C1C), fontSize: 12, fontWeight: FontWeight.w700)),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dlgCtx),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1F1619),
                          side: const BorderSide(color: Color(0xFFD6CEC2)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Cancel', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(dlgCtx);
                          _updateOrderProgress(orderNum, targetPct);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF881337),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        child: Text('Confirm $targetPct% âœ“', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _open75PreviewModal(BuildContext context, Map<String, dynamic> order) {
    final orderNum = (order['orderNumber'] ?? '').toString();
    final existingDraft = (order['draftVideoUrl'] ?? '').toString().trim();
    final ctrl = TextEditingController(text: existingDraft);
    bool uploading = false;

    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Dialog(
          backgroundColor: const Color(0xFFFFFDF9),
          surfaceTintColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 400),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFFBE123C), Color(0xFF881337)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(13),
                          ),
                          child: const Icon(Icons.podcasts_rounded, color: Colors.white, size: 20),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '75% Preview Cut â€¢ #$orderNum',
                                style: const TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w900, fontSize: 16),
                              ),
                              const Text(
                                'Unlock Live Watch Party for Client',
                                style: TextStyle(color: Color(0xFF881337), fontWeight: FontWeight.w700, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close_rounded, color: Color(0xFF5C4D52)),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Upload your 75% rough cut so the client can play the edited video in Live Watch Party & confirm before final export.',
                      style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12, height: 1.38),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ctrl,
                            style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13),
                            decoration: InputDecoration(
                              hintText: 'Upload 75% cut or paste URL...',
                              hintStyle: const TextStyle(color: Color(0xFF9E8D93), fontSize: 12.5),
                              filled: true,
                              fillColor: const Color(0xFFF6F1EC),
                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        ElevatedButton.icon(
                          onPressed: uploading
                              ? null
                              : () async {
                                  setModalState(() => uploading = true);
                                  _isPickingMedia = true;
                                  final uploaded = await WebUploadHelper.pickAndUploadVideo();
                                  _isPickingMedia = false;
                                  if (ctx.mounted) setModalState(() => uploading = false);
                                  if (uploaded != null) {
                                    final stored = (uploaded['storedName'] ?? '').toString();
                                    if (stored.isNotEmpty) {
                                      ctrl.text = '${ApiConfig.baseUrl}/api/media/stream/$stored';
                                    }
                                  }
                                },
                          icon: uploading
                              ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.upload_file_rounded, size: 16, color: Colors.white),
                          label: const Text('Upload', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF881337),
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFFBE123C), Color(0xFF881337)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF881337).withValues(alpha: 0.28),
                            blurRadius: 10,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ElevatedButton.icon(
                        onPressed: uploading
                            ? null
                            : () async {
                                if (ctrl.text.trim().isEmpty) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(backgroundColor: Color(0xFFB91C1C), content: Text('Upload a preview clip first so client can play it live!')),
                                  );
                                  return;
                                }
                                Navigator.pop(ctx);
                                await _updateOrderProgress(orderNum, 75, draftVideoUrl: ctrl.text.trim());
                              },
                        icon: const Icon(Icons.podcasts_rounded, size: 18, color: Colors.white),
                        label: const Text('Mark 75% & Unlock Watch Party â†’', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showDeliveryDialog(BuildContext context, String orderNum) {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    bool isUploadingDraft = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFFAF6F0),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) => Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
              top: 24,
              left: 20,
              right: 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Deliver Draft: #$orderNum', style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.bold, fontSize: 17)),
                      IconButton(icon: const Icon(Icons.close, color: Color(0xFF6E5D53)), onPressed: () => Navigator.pop(ctx)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Text('Upload Edited Draft (.mp4) or Paste URL', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _draftUrlController,
                          style: const TextStyle(color: Color(0xFF241914), fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Upload draft video or paste stream URL...',
                            hintStyle: const TextStyle(color: Color(0xFF9C8B7E), fontSize: 12.5),
                            prefixIcon: const Icon(Icons.link, color: Color(0xFF9F1239), size: 20),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE0D5C5))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: isUploadingDraft
                            ? null
                            : () async {
                                setModalState(() => isUploadingDraft = true);
                                _isPickingMedia = true;
                                final uploaded = await WebUploadHelper.pickAndUploadVideo();
                                _isPickingMedia = false;
                                if (ctx.mounted) {
                                  setModalState(() => isUploadingDraft = false);
                                }
                                if (uploaded != null) {
                                  final stored = (uploaded['storedName'] ?? '').toString();
                                  if (stored.isNotEmpty) {
                                    _draftUrlController.text = '${ApiConfig.baseUrl}/api/media/stream/$stored';
                                    scaffoldMessenger.showSnackBar(
                                      SnackBar(backgroundColor: Colors.green, content: Text('Draft uploaded: ${uploaded['originalName'] ?? stored}')),
                                    );
                                  }
                                }
                              },
                        icon: isUploadingDraft
                            ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                            : const Icon(Icons.upload_file_rounded, size: 16, color: Colors.white),
                        label: const Text('Upload', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF9F1239),
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  const Text('Editor Notes & Changes Done', style: TextStyle(color: Color(0xFF6E5D53), fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _deliveryNotesController,
                    maxLines: 3,
                    style: const TextStyle(color: Color(0xFF241914), fontSize: 13),
                    decoration: InputDecoration(
                      hintText: 'e.g. Added sound effects, color grading LUT, volume leveling...',
                      hintStyle: const TextStyle(color: Color(0xFF9C8B7E), fontSize: 12.5),
                      filled: true,
                      fillColor: Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE0D5C5))),
                    ),
                  ),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        if (_draftUrlController.text.trim().isEmpty) {
                          scaffoldMessenger.showSnackBar(
                            const SnackBar(backgroundColor: Colors.redAccent, content: Text('Please upload your edited draft or paste a URL first.')),
                          );
                          return;
                        }
                        Navigator.pop(ctx);
                        try {
                          await http.post(
                            Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/deliver'),
                            headers: {'Content-Type': 'application/json'},
                            body: jsonEncode({
                              'draftVideoUrl': _draftUrlController.text.trim(),
                              'deliveryNotes': _deliveryNotesController.text.trim(),
                            }),
                          );

                          scaffoldMessenger.showSnackBar(
                            const SnackBar(
                              backgroundColor: Color(0xFF881337),
                              content: Text('Draft delivered successfully! Client notified for review.'),
                            ),
                          );
                          _fetchAllData();
                        } catch (_) {}
                      },
                      icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF9F1239),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      label: const Text(
                        'Deliver Draft to Client',
                        style: TextStyle(color: Color(0xFFFAF6F0), fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _openStudioToolkitSheet(double grossEarnings) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFFFBF4),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Studio Toolkit & Perks',
                style: TextStyle(color: Color(0xFF241914), fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: _buildQuickToolPill(
                        icon: Icons.insights_rounded,
                        label: 'Analytics',
                        color: const Color(0xFF9F1239),
                        bgColor: const Color(0xFFFFE4E6),
                        onTap: () {
                          Navigator.pop(ctx);
                          _openAnalyticsScreen(grossEarnings);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SizedBox(
                      height: 54,
                      child: _buildQuickToolPill(
                        icon: Icons.workspace_premium_rounded,
                        label: 'Tier Perks',
                        color: const Color(0xFF881337),
                        bgColor: const Color(0xFFFCE7F3),
                        onTap: () {
                          Navigator.pop(ctx);
                          _openTierPerksScreen();
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inProgressOrders = _editorOrders.where((o) => o['status'] == 'IN_PROGRESS').toList();
    final reviewOrders = _editorOrders.where((o) => o['status'] == 'DRAFT_SUBMITTED' || o['status'] == 'CUSTOMER_REVIEW' || o['status'] == 'REVISION_REQUESTED').toList();
    final completedOrders = _editorOrders.where((o) => o['status'] == 'COMPLETED').toList();

    double grossEarnings = 0;
    double netReleasedEarnings = 0;
    for (var o in completedOrders) {
      final grossVal = (o['totalPrice'] is num) ? (o['totalPrice'] as num).toDouble() : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0);
      final netVal = (o['editorNetAmount'] is num) ? (o['editorNetAmount'] as num).toDouble() : grossVal;
      grossEarnings += grossVal;
      netReleasedEarnings += netVal;
    }
    double withdrawnEarnings = 0;
    for (var p in _payoutHistory) {
      withdrawnEarnings += (p['amount'] is num) ? (p['amount'] as num).toDouble() : (double.tryParse(p['amount']?.toString() ?? '0') ?? 0);
    }
    final double totalEarnings = (_editorWallet?['availableBalance'] is num)
        ? (_editorWallet!['availableBalance'] as num).toDouble()
        : (netReleasedEarnings - withdrawnEarnings).clamp(0.0, double.infinity);

    final kycStatus = (_editorProfile?['kycStatus'] ?? 'APPROVED').toString().toUpperCase();
    if (!_isLoading && _editorProfile != null && kycStatus != 'APPROVED') {
      return EditorKycScreen(
        editorName: widget.editorName,
        editorEmail: widget.editorEmail,
        embeddedGate: true,
        onApprovedOrUpdated: _fetchAllData,
      );
    }

    final badge = _editorProfile?['badge'] ?? 'PRO';
    final rating = _editorProfile?['rating'] ?? 0.0;
    final rawPhoto = (_editorProfile?['profilePhotoUrl'] ?? _editorProfile?['avatar'] ?? '').toString().trim();
    final photoUrl = rawPhoto.isEmpty ? null : (rawPhoto.startsWith('http') ? rawPhoto : '${ApiConfig.baseUrl}$rawPhoto');

    return Scaffold(
      key: _scaffoldKey,
      endDrawer: NotificationDrawerWidget(
        notifications: _notifications,
        onNotificationTap: _handleNotificationTap,
        onMarkAllRead: () {
          setState(() {
            for (var n in _notifications) {
              n.isRead = true;
            }
          });
        },
        onClearAll: () {
          setState(() {
            _notifications.clear();
          });
        },
      ),
      backgroundColor: const Color(0xFFF6F1EC),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(70),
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
                color: const Color(0xFF701A3C).withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  GestureDetector(
                    onTap: () => setState(() => _selectedNavTab = 4),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFFDA4AF), width: 1.8),
                      ),
                      child: CircleAvatar(
                        radius: 17.5,
                        backgroundColor: const Color(0xFFFFFDF9),
                        backgroundImage: photoUrl != null ? NetworkImage(photoUrl) : null,
                        child: photoUrl == null
                            ? Text(
                                widget.editorName.trim().isNotEmpty
                                    ? widget.editorName.trim().split(' ').map((e) => e.isNotEmpty ? e[0].toUpperCase() : '').take(2).join()
                                    : 'ED',
                                style: const TextStyle(color: Color(0xFF881337), fontWeight: FontWeight.w900, fontSize: 12.5),
                              )
                            : null,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'EditGo Partner',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 15, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          '${widget.editorName.trim().isEmpty ? 'Editor' : '${widget.editorName.trim()[0].toUpperCase()}${widget.editorName.trim().substring(1)}'} â€¢ $ratingâ˜… Pro',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.8, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () => _toggleDuty(!_isOnDuty),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                      decoration: BoxDecoration(
                        color: _isOnDuty ? const Color(0xFFFFFDF9) : Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: _isOnDuty ? const Color(0xFFBE123C) : const Color(0xFFE4E4E7),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            _isOnDuty ? 'ON DUTY' : 'OFFLINE',
                            style: TextStyle(
                              color: _isOnDuty ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFFFFFDF9), size: 19),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(),
                    tooltip: 'Client Chats',
                    onPressed: _openClientChatsInbox,
                  ),
                  IconButton(
                    icon: const Icon(Icons.grid_view_rounded, color: Color(0xFFFFFDF9), size: 19),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(),
                    tooltip: 'Studio Toolkit',
                    onPressed: () => _openStudioToolkitSheet(grossEarnings),
                  ),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.notifications_none_rounded, color: Color(0xFFFFFDF9), size: 21),
                        tooltip: 'Studio Alerts',
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(),
                        onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
                      ),
                      if (_unreadNotificationCount > 0)
                        Positioned(
                          right: 3,
                          top: 3,
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: const Color(0xFFFB7185),
                              shape: BoxShape.circle,
                              border: Border.all(color: const Color(0xFF881337), width: 1.2),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  if (_backendError != null)
                    Container(
                      width: double.infinity,
                      color: const Color(0xFFFEE2E2),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      child: Row(
                        children: [
                          const Icon(Icons.cloud_off_rounded, color: Color(0xFFB91C1C), size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _backendError!,
                              style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 11, fontWeight: FontWeight.w600),
                            ),
                          ),
                          TextButton(
                            onPressed: _fetchAllData,
                            child: const Text('Retry', style: TextStyle(color: Color(0xFFB91C1C), fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),

                  Expanded(
                    child: _selectedNavTab == 0
                        ? _buildDashboardHomeOverview(
                            totalEarnings: totalEarnings,
                            grossEarnings: grossEarnings,
                            inProgressOrders: inProgressOrders,
                            reviewOrders: reviewOrders,
                            completedOrders: completedOrders,
                            badge: badge.toString(),
                          )
                        : _selectedNavTab == 1
                            ? _buildOrdersHubView(
                                inProgressOrders: inProgressOrders,
                                reviewOrders: reviewOrders,
                                completedOrders: completedOrders,
                              )
                            : _selectedNavTab == 2
                                ? _buildLiveRoomHubView(
                                    inProgressOrders: inProgressOrders,
                                    reviewOrders: reviewOrders,
                                  )
                                : _selectedNavTab == 3
                                    ? WalletPayoutsScreen(
                                        editorName: widget.editorName,
                                        initialBalance: totalEarnings,
                                        completedOrders: completedOrders,
                                        pendingOrders: [...inProgressOrders, ...reviewOrders],
                                        embedded: true,
                                        onBalanceChanged: _fetchAllData,
                                      )
                                    : EditorProfileScreen(
                                        editorName: widget.editorName,
                                        editorEmail: widget.editorEmail,
                                        embedded: true,
                                        onProfileUpdated: _fetchAllData,
                                      ),
                  ),
                ],
              ),
            ),
          ),
          if (_incomingAlert != null) _buildIncomingAlertBanner(),
        ],
      ),
      // Mobile-First 5-Tab Bottom Navigation Bar
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Color(0xFFFFFDF9),
          border: Border(top: BorderSide(color: Color(0xFFE7DFD8))),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: _buildBottomNavItem(
                    Icons.space_dashboard_rounded,
                    'Home',
                    _selectedNavTab == 0,
                    () => setState(() => _selectedNavTab = 0),
                  ),
                ),
                Expanded(
                  child: _buildBottomNavItem(
                    Icons.receipt_long_rounded,
                    'Orders',
                    _selectedNavTab == 1,
                    () => setState(() => _selectedNavTab = 1),
                    badgeCount: inProgressOrders.length + _marketplaceQueue.length + reviewOrders.length,
                  ),
                ),
                Expanded(
                  child: _buildBottomNavItem(
                    Icons.podcasts_rounded,
                    'Live Room',
                    _selectedNavTab == 2,
                    () => setState(() => _selectedNavTab = 2),
                    hasLiveDot: _liveRoomStates.values.any(
                      (s) => s['liveStreamStatus'] == 'LIVE' || (s['liveStreamStatus'] == 'REQUESTED' && s['requestedByRole'] == 'CLIENT'),
                    ),
                  ),
                ),
                Expanded(
                  child: _buildBottomNavItem(
                    Icons.account_balance_wallet_rounded,
                    'Earnings',
                    _selectedNavTab == 3,
                    () => setState(() => _selectedNavTab = 3),
                  ),
                ),
                Expanded(
                  child: _buildBottomNavItem(
                    Icons.person_outline_rounded,
                    'Profile',
                    _selectedNavTab == 4,
                    () => setState(() => _selectedNavTab = 4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildQuickToolPill({
    required IconData icon,
    required String label,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.18)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 17, color: color),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNavItem(
    IconData icon,
    String label,
    bool isSelected,
    VoidCallback onTap, {
    int badgeCount = 0,
    bool hasLiveDot = false,
  }) {
    final color = isSelected ? const Color(0xFF881337) : const Color(0xFF71717A);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(icon, color: color, size: 21),
                if (badgeCount > 0)
                  Positioned(
                    right: -8,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 1),
                      decoration: BoxDecoration(
                        color: const Color(0xFFBE123C),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        badgeCount > 9 ? '9+' : '$badgeCount',
                        style: const TextStyle(color: Colors.white, fontSize: 8.5, fontWeight: FontWeight.w800),
                      ),
                    ),
                  )
                else if (hasLiveDot)
                  Positioned(
                    right: -3,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(color: Color(0xFFBE123C), shape: BoxShape.circle),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: color, fontSize: 10, fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  void _openClientChatsInbox() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ClientChatsInboxScreen(
          editorName: widget.editorName,
          orders: _editorOrders,
        ),
      ),
    ).then((_) => _fetchAllData());
  }

  Widget _buildDashboardHomeOverview({
    required double totalEarnings,
    required double grossEarnings,
    required List<Map<String, dynamic>> inProgressOrders,
    required List<Map<String, dynamic>> reviewOrders,
    required List<Map<String, dynamic>> completedOrders,
    required String badge,
  }) {
    final profileCompletedCount = (_editorProfile?['completedOrders'] is num)
        ? (_editorProfile!['completedOrders'] as num).toInt()
        : completedOrders.length;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Hero Wallet & Daily Goal Card (3D Rich Wine Crimson Glossy Studio Card)
          Container(
            margin: const EdgeInsets.only(top: 2, bottom: 12),
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF5B122F), Color(0xFF881337), Color(0xFFBE123C)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16), width: 1.2),
              boxShadow: [
                BoxShadow(color: const Color(0xFF881337).withValues(alpha: 0.32), blurRadius: 16, offset: const Offset(0, 7)),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'STUDIO WALLET & EARNINGS',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Color(0xFFFECDD3), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            crossAxisAlignment: WrapCrossAlignment.end,
                            spacing: 8,
                            children: [
                              Text(
                                'â‚¹${totalEarnings.toInt()}',
                                style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 28, fontWeight: FontWeight.w900),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  (_editorWallet?['escrowHeldNet'] is num && (_editorWallet!['escrowHeldNet'] as num) > 0)
                                      ? 'In Escrow â‚¹${(_editorWallet!['escrowHeldNet'] as num).toInt()}'
                                      : 'Gross â‚¹${grossEarnings.toInt()}',
                                  style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      onPressed: () => _openWalletPayouts(totalEarnings, completedOrders),
                      icon: const Icon(Icons.account_balance_wallet_rounded, size: 15, color: Color(0xFF881337)),
                      label: const Text('Withdraw', style: TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w800)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFFDF9),
                        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${completedOrders.length} / 10 Edits to Elite Partner Tier',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${inProgressOrders.length} Live',
                      style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 11, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (completedOrders.length / 10).clamp(0.08, 1.0),
                    minHeight: 6,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    color: const Color(0xFFFDA4AF),
                  ),
                ),
              ],
            ),
          ),

          // Live Duty Radar Strip
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE7DFD8)),
            ),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _isOnDuty ? const Color(0xFFBE123C) : const Color(0xFF9CA3AF),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _isOnDuty
                        ? 'Radar Active â€¢ Ready for Live Briefs'
                        : 'Offline â€¢ Tap Go Online to receive orders',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Color(0xFF1F1619), fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                if (!_isOnDuty)
                  ElevatedButton(
                    onPressed: () => _toggleDuty(true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF881337),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                    child: const Text('Go Online', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                  )
                else
                  InkWell(
                    onTap: () {
                      setState(() => _selectedNavTab = 1);
                      _tabController.animateTo(1);
                    },
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: _marketplaceQueue.isNotEmpty ? const Color(0xFFFFE4E6) : const Color(0xFFF6F1EC),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${_marketplaceQueue.length} in Queue',
                        style: TextStyle(
                          color: _marketplaceQueue.isNotEmpty ? const Color(0xFF9F1239) : const Color(0xFF5C4D52),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Current Live Order Summary Header + Shortcut to Dedicated Orders Tab
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                inProgressOrders.isNotEmpty ? 'CURRENT LIVE BRIEF' : 'STUDIO STATUS',
                style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7),
              ),
              InkWell(
                onTap: () => setState(() => _selectedNavTab = 1),
                child: Text(
                  'All Orders (${inProgressOrders.length + _marketplaceQueue.length + reviewOrders.length + completedOrders.length}) â†’',
                  style: const TextStyle(color: Color(0xFF881337), fontSize: 11.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          if (inProgressOrders.isNotEmpty)
            _buildOrderCard(inProgressOrders.first, tabType: 'ACTIVE')
          else
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFDF9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE7DFD8)),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                    child: const Icon(Icons.radar_rounded, color: Color(0xFF9F1239), size: 28),
                  ),
                  const SizedBox(height: 10),
                  const Text('Studio Standby â€¢ Radar Live', style: TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 4),
                  const Text(
                    'New briefs appear instantly as pop-ups while you are ON DUTY.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11.5),
                  ),
                ],
              ),
            ),

          if (_marketplaceQueue.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFDF9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFFECDD3)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: const Color(0xFFFFE4E6), borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.flash_on_rounded, color: Color(0xFF9F1239), size: 20),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${_marketplaceQueue.length} Brief Waiting in Queue',
                          style: const TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w800, fontSize: 13),
                        ),
                        Text(
                          'Order #${_marketplaceQueue.first['orderNumber']} â€¢ â‚¹${_marketplaceQueue.first['totalPrice']?.toInt() ?? 49}',
                          style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11.5),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    onPressed: () {
                      setState(() => _selectedNavTab = 1);
                      _tabController.animateTo(1);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF881337),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                    child: const Text('Claim â†’', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5)),
                  ),
                ],
              ),
            ),

          // Vibrant 3D Claymorphic Studio Toolkit
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('STUDIO TOOLKIT', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
              Text('Quick Access', style: TextStyle(color: const Color(0xFF881337).withValues(alpha: 0.75), fontSize: 10.5, fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _build3DToolkitTile(
                  icon: Icons.chat_bubble_rounded,
                  title: 'Client Chats',
                  subtitle: '${inProgressOrders.length + reviewOrders.length} active threads',
                  gradColors: const [Color(0xFF9F1239), Color(0xFF5B122F)],
                  iconColor: const Color(0xFF881337),
                  onTap: _openClientChatsInbox,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _build3DToolkitTile(
                  icon: Icons.insights_rounded,
                  title: 'Analytics',
                  subtitle: 'â‚¹${grossEarnings.toInt()} â€¢ Live DB',
                  gradColors: const [Color(0xFFD97706), Color(0xFF92400E)],
                  iconColor: const Color(0xFFB45309),
                  onTap: () => _openAnalyticsScreen(grossEarnings),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 3D Glossy Partner Performance Mini-Stat Cards
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('PARTNER PERFORMANCE', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
              Text(badge, style: const TextStyle(color: Color(0xFFB45309), fontSize: 10.5, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 8),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _build3DPerfTile(
                  icon: Icons.timer_rounded,
                  label: 'Turnaround',
                  value: (_editorProfile?['speed'] ?? '22m avg').toString().replaceAll(' delivery', ''),
                  sub: 'Avg Speed',
                  gradColors: const [Color(0xFFFFF1F2), Color(0xFFFFE4E6)],
                  accentColor: const Color(0xFF881337),
                  borderColor: const Color(0xFFFECDD3),
                ),
                const SizedBox(width: 8),
                _build3DPerfTile(
                  icon: Icons.workspace_premium_rounded,
                  label: 'Deliveries',
                  value: '$profileCompletedCount Edits',
                  sub: badge,
                  gradColors: const [Color(0xFFFFFBEB), Color(0xFFFEF3C7)],
                  accentColor: const Color(0xFFB45309),
                  borderColor: const Color(0xFFFDE68A),
                ),
                const SizedBox(width: 8),
                _build3DPerfTile(
                  icon: Icons.bolt_rounded,
                  label: 'Pipeline',
                  value: '${inProgressOrders.length} Live',
                  sub: '${reviewOrders.length} in review',
                  gradColors: const [Color(0xFFFDF2F8), Color(0xFFFCE7F3)],
                  accentColor: const Color(0xFF9F1239),
                  borderColor: const Color(0xFFFBCFE8),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOrdersHubView({
    required List<Map<String, dynamic>> inProgressOrders,
    required List<Map<String, dynamic>> reviewOrders,
    required List<Map<String, dynamic>> completedOrders,
  }) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Orders & Studio Queue',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Color(0xFF1F1619), fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${inProgressOrders.length + _marketplaceQueue.length + reviewOrders.length} Open',
                style: const TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(14, 0, 14, 6),
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFFEBE3DC),
            borderRadius: BorderRadius.circular(24),
          ),
          child: TabBar(
            controller: _tabController,
            dividerColor: Colors.transparent,
            indicatorSize: TabBarIndicatorSize.tab,
            labelPadding: const EdgeInsets.symmetric(horizontal: 4),
            indicator: BoxDecoration(
              color: const Color(0xFF881337),
              borderRadius: BorderRadius.circular(20),
            ),
            labelColor: const Color(0xFFFFFDF9),
            unselectedLabelColor: const Color(0xFF5C4D52),
            labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5),
            unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11),
            tabs: [
              Tab(height: 34, child: FittedBox(fit: BoxFit.scaleDown, child: Text('Active (${inProgressOrders.length})'))),
              Tab(height: 34, child: FittedBox(fit: BoxFit.scaleDown, child: Text('Queue (${_marketplaceQueue.length})'))),
              Tab(height: 34, child: FittedBox(fit: BoxFit.scaleDown, child: Text('Review (${reviewOrders.length})'))),
              Tab(height: 34, child: FittedBox(fit: BoxFit.scaleDown, child: Text('Done (${completedOrders.length})'))),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [
              _buildOrdersList(inProgressOrders, tabType: 'ACTIVE'),
              _buildOrdersList(_marketplaceQueue, tabType: 'QUEUE'),
              _buildOrdersList(reviewOrders, tabType: 'REVIEW'),
              _buildOrdersList(completedOrders, tabType: 'DONE'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLiveRoomHubView({
    required List<Map<String, dynamic>> inProgressOrders,
    required List<Map<String, dynamic>> reviewOrders,
  }) {
    final watchable = [...inProgressOrders, ...reviewOrders];
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Live Watch Party Rooms',
            style: TextStyle(color: Color(0xFF1F1619), fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Unlocks automatically at 75% â€” share your rough cut to watch & confirm live with clients.',
            style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12),
          ),
          const SizedBox(height: 14),
          if (watchable.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFDF9),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE7DFD8)),
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: const BoxDecoration(color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                    child: const Icon(Icons.podcasts_rounded, color: Color(0xFF9F1239), size: 30),
                  ),
                  const SizedBox(height: 10),
                  const Text('No Active Watch Parties', style: TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w800, fontSize: 15)),
                  const SizedBox(height: 4),
                  const Text(
                    'Accept an order from the Orders Queue to launch a synchronized live review room.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () {
                      setState(() => _selectedNavTab = 1);
                      _tabController.animateTo(1);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF881337),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Browse Orders Queue'),
                  ),
                ],
              ),
            )
          else
            ...watchable.map((ord) {
              final ordNum = (ord['orderNumber'] ?? '').toString();
              final cust = (ord['customerName'] ?? 'Client').toString();
              final cat = (ord['categoryName'] ?? 'Reel').toString();
              final st = (ord['status'] ?? '').toString();
              final roomState = _liveRoomStates[ordNum];
              final liveSt = (roomState?['liveStreamStatus'] ?? 'IDLE').toString();
              final reqRole = (roomState?['requestedByRole'] ?? '').toString();
              final clientReq = liveSt == 'REQUESTED' && reqRole == 'CLIENT';
              final int pct = (ord['editProgressPercent'] is num)
                  ? (ord['editProgressPercent'] as num).toInt()
                  : (st == 'DRAFT_SUBMITTED' || st == 'CUSTOMER_REVIEW' || st == 'REVISION_REQUESTED' ? 90 : 0);
              final bool hasPreview = (ord['draftVideoUrl'] ?? '').toString().trim().isNotEmpty;
              final bool isRoomUnlocked = pct >= 75 ||
                  hasPreview ||
                  st == 'DRAFT_SUBMITTED' ||
                  st == 'CUSTOMER_REVIEW' ||
                  st == 'REVISION_REQUESTED' ||
                  clientReq ||
                  liveSt == 'LIVE';

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF9),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: clientReq || liveSt == 'LIVE'
                        ? const Color(0xFF9F1239)
                        : (isRoomUnlocked ? const Color(0xFF86EFAC) : const Color(0xFFE7DFD8)),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: isRoomUnlocked
                                ? (clientReq || liveSt == 'LIVE' ? const Color(0xFFFFE4E6) : const Color(0xFFDCFCE7))
                                : const Color(0xFFF3ECE2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            !isRoomUnlocked
                                ? Icons.lock_rounded
                                : (clientReq || liveSt == 'LIVE' ? Icons.sensors_rounded : Icons.lock_open_rounded),
                            color: !isRoomUnlocked
                                ? const Color(0xFF8C7A7F)
                                : (clientReq || liveSt == 'LIVE' ? const Color(0xFF9F1239) : const Color(0xFF15803D)),
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$cat â€¢ #$ordNum',
                                style: const TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w800, fontSize: 13.5),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isRoomUnlocked
                                    ? 'Client: $cust â€¢ $pct% Preview Ready'
                                    : 'Client: $cust â€¢ $pct% done (Unlocks at 75%)',
                                style: TextStyle(
                                  color: isRoomUnlocked ? const Color(0xFF15803D) : const Color(0xFF5C4D52),
                                  fontSize: 11.5,
                                  fontWeight: isRoomUnlocked ? FontWeight.w700 : FontWeight.w500,
                                ),
                              ),
                              if (clientReq)
                                const Padding(
                                  padding: EdgeInsets.only(top: 3),
                                  child: Text(
                                    'Client requested live watch party!',
                                    style: TextStyle(color: Color(0xFF9F1239), fontWeight: FontWeight.w800, fontSize: 11),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (!isRoomUnlocked)
                          OutlinedButton.icon(
                            onPressed: () {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFF881337),
                                  content: Text('Order #$ordNum is at $pct%. Upload 75% Preview Cut to unlock Live Room!'),
                                ),
                              );
                              _open75PreviewModal(context, ord);
                            },
                            icon: const Icon(Icons.lock_outline_rounded, size: 14, color: Color(0xFF5C4D52)),
                            label: Text('Locked ($pct%)', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Color(0xFF5C4D52))),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFF6F1EC),
                              side: const BorderSide(color: Color(0xFFD6CEC2)),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          )
                        else
                          ElevatedButton.icon(
                            onPressed: () => _openLiveSyncRoom(ord),
                            icon: Icon(clientReq ? Icons.sensors_rounded : Icons.lock_open_rounded, size: 14),
                            label: Text(clientReq ? 'Join Live' : 'Open Room', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF881337),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              elevation: 0,
                            ),
                          ),
                      ],
                    ),
                    if (!isRoomUnlocked) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: (pct / 100.0).clamp(0.05, 1.0),
                          minHeight: 5,
                          backgroundColor: const Color(0xFFE7DFD8),
                          color: const Color(0xFF881337),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _build3DToolkitTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Color> gradColors,
    required Color iconColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: gradColors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: gradColors.first.withValues(alpha: 0.28),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(color: Colors.black.withValues(alpha: 0.16), blurRadius: 6, offset: const Offset(0, 3)),
                ],
              ),
              child: Icon(icon, size: 18, color: iconColor),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 12.8, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 10, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _build3DPerfTile({
    required IconData icon,
    required String label,
    required String value,
    required String sub,
    required List<Color> gradColors,
    required Color accentColor,
    required Color borderColor,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: gradColors, begin: Alignment.topLeft, end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(color: accentColor.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 4)),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                boxShadow: [
                  BoxShadow(color: accentColor.withValues(alpha: 0.14), blurRadius: 6, offset: const Offset(0, 3)),
                ],
              ),
              child: Icon(icon, size: 16, color: accentColor),
            ),
            const SizedBox(height: 8),
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 10, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: accentColor, fontSize: 13.5, fontWeight: FontWeight.w900)),
            const SizedBox(height: 1),
            Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 9.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  ({String asset, Color bg}) _categoryStudioThumb(String category) {
    final t = category.toLowerCase();
    if (t.contains('short')) return (asset: 'assets/images/cat_shorts.jpg', bg: const Color(0xFFFCE2BE));
    if (t.contains('cinema')) return (asset: 'assets/images/cat_cinematic.jpg', bg: const Color(0xFF00ACA6));
    if (t.contains('wedding')) return (asset: 'assets/images/cat_wedding.jpg', bg: const Color(0xFFF4B4CE));
    if (t.contains('podcast')) return (asset: 'assets/images/cat_podcasts.jpg', bg: const Color(0xFF2CB5E8));
    if (t.contains('slow')) return (asset: 'assets/images/cat_slowmo.jpg', bg: const Color(0xFFF39C12));
    if (t.contains('thumb')) return (asset: 'assets/images/cat_thumbnails.jpg', bg: const Color(0xFF6326DC));
    if (t.contains('poster')) return (asset: 'assets/images/cat_posters.png', bg: const Color(0xFFF43F5E));
    if (t.contains('product')) return (asset: 'assets/images/cat_product_ads.jpg', bg: const Color(0xFF0CAF72));
    if (t.contains('vlog')) return (asset: 'assets/images/cat_vlogs.png', bg: const Color(0xFF2563EB));
    if (t.contains('invite')) return (asset: 'assets/images/cat_invites.png', bg: const Color(0xFFC4B5FD));
    if (t.contains('logo') || t.contains('intro')) return (asset: 'assets/images/cat_logo_intro.png', bg: const Color(0xFF99F6E4));
    return (asset: 'assets/images/cat_reels.jpg', bg: const Color(0xFFF9C80E));
  }

  Widget _buildIncomingAlertBanner() {
    final order = _incomingAlert!;
    final orderNum = (order['orderNumber'] ?? 'Unknown').toString();
    final price = (order['totalPrice'] is num) ? (order['totalPrice'] as num).toInt().toString() : (order['totalPrice'] ?? '280').toString();
    final durVal = (order['videoDurationSeconds'] is num) ? (order['videoDurationSeconds'] as num).toInt() : 60;
    final durFormatted = '${durVal ~/ 60}:${(durVal % 60).toString().padLeft(2, '0')}';
    final cat = (order['categoryName'] ?? 'Instagram Reel').toString();
    final customer = (order['customerName'] ?? 'Client').toString();
    final instructions = (order['instructions'] ?? 'Follow client brief').toString();
    final voiceUrl = (order['voiceInstructionUrl'] ?? '').toString().trim();
    final voiceDur = (order['voiceInstructionDurationSeconds'] is num) ? (order['voiceInstructionDurationSeconds'] as num).toInt() : 0;
    final voiceDurFmt = '${voiceDur ~/ 60}:${(voiceDur % 60).toString().padLeft(2, '0')}';
    final timerText = '${(_alertCountdown ~/ 60).toString().padLeft(2, '0')}:${(_alertCountdown % 60).toString().padLeft(2, '0')}';
    final progress = (_alertCountdown / 180.0).clamp(0.0, 1.0);
    final isPlayingVoice = _playingVoiceOrderNum == orderNum;

    return Positioned.fill(
      child: Container(
        color: const Color(0x991C1410),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF6F0),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 30,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                          decoration: BoxDecoration(
                            color: order['status'] == 'MATCHING' ? const Color(0xFFB45309) : const Color(0xFF9F1239),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            order['status'] == 'MATCHING'
                                ? 'LIVE BROADCAST â€¢ #$orderNum'
                                : 'DIRECT REQUEST â€¢ #$orderNum',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11, letterSpacing: 0.5),
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 16,
                              color: _alertCountdown <= 30 ? const Color(0xFFDC2626) : const Color(0xFF9F1239),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              timerText,
                              style: TextStyle(
                                color: _alertCountdown <= 30 ? const Color(0xFFDC2626) : const Color(0xFF9F1239),
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor: const Color(0xFFE7DFD5),
                        color: _alertCountdown <= 30 ? const Color(0xFFDC2626) : const Color(0xFF9F1239),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE2),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'ESCROW SECURED â€¢ YOUR NET',
                                    style: TextStyle(color: Color(0xFF0F766E), fontSize: 9.5, fontWeight: FontWeight.w800, letterSpacing: 0.5),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'â‚¹${(order['editorNetAmount'] is num) ? (order['editorNetAmount'] as num).toInt() : ((int.tryParse(price) ?? 0) * 0.9).round()}',
                                    style: const TextStyle(color: Color(0xFF881337), fontWeight: FontWeight.w900, fontSize: 28),
                                  ),
                                  Text(
                                    'Order â‚¹$price â€¢ 100% Held in Escrow',
                                    style: const TextStyle(color: Color(0xFF0F766E), fontSize: 10.5, fontWeight: FontWeight.w700),
                                  ),
                                ],
                              ),
                            ),
                            Container(width: 1, color: const Color(0xFFE0D5C5), margin: const EdgeInsets.symmetric(horizontal: 12)),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text(
                                    'CLIP DURATION',
                                    style: TextStyle(color: Color(0xFF6E5D53), fontSize: 9.5, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '$durFormatted Reel',
                                    style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.w800, fontSize: 16),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    cat,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 11.5),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Brief from Client: $customer',
                      style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      instructions,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Color(0xFF4B3D35), fontSize: 12.5, height: 1.4),
                    ),
                    if (voiceUrl.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: () => _toggleOrderVoiceInstruction(orderNum, voiceUrl),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isPlayingVoice ? const Color(0xFFFFE4E6) : const Color(0xFFF3ECE2),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isPlayingVoice ? const Color(0xFF9F1239) : const Color(0xFFE0D5C5),
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: isPlayingVoice ? const Color(0xFF9F1239) : const Color(0xFF241914),
                                child: Icon(
                                  isPlayingVoice ? Icons.stop_rounded : Icons.play_arrow_rounded,
                                  color: const Color(0xFFFAF6F0),
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: List.generate(18, (idx) {
                                        final heights = [6.0, 12.0, 8.0, 16.0, 11.0, 14.0, 7.0, 15.0, 10.0, 13.0, 8.0, 11.0, 6.0, 14.0, 9.0, 12.0, 7.0, 10.0];
                                        return Expanded(
                                          child: Container(
                                            margin: const EdgeInsets.symmetric(horizontal: 1),
                                            height: heights[idx],
                                            decoration: BoxDecoration(
                                              color: isPlayingVoice
                                                  ? const Color(0xFF9F1239)
                                                  : (idx < 7 ? const Color(0xFF241914) : const Color(0xFFC5B9AC)),
                                              borderRadius: BorderRadius.circular(2),
                                            ),
                                          ),
                                        );
                                      }),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      isPlayingVoice
                                          ? 'Playing Voice Brief...'
                                          : 'Voice Brief (${voiceDur > 0 ? voiceDurFmt : 'Audio'})',
                                      style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 11, fontWeight: FontWeight.w600),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _rejectOrder(orderNum),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF241914),
                              side: const BorderSide(color: Color(0xFFD6CEC2), width: 1.2),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: const Text('Reject', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton(
                            onPressed: () => _acceptOrder(orderNum),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF9F1239),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: 0,
                            ),
                            child: const Text('Accept & Edit', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildOrdersList(List<Map<String, dynamic>> orders, {required String tabType}) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF881337)));
    }

    if (orders.isEmpty) {
      String msg = 'No active orders in progress';
      if (tabType == 'QUEUE') msg = 'No new orders waiting in marketplace queue';
      if (tabType == 'REVIEW') msg = 'No drafts awaiting client review';
      if (tabType == 'DONE') msg = 'No completed projects yet';

      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                child: Icon(
                  tabType == 'DONE'
                      ? Icons.verified_outlined
                      : (tabType == 'QUEUE'
                          ? Icons.inbox_rounded
                          : (tabType == 'ACTIVE' ? Icons.movie_creation_outlined : Icons.rate_review_outlined)),
                  size: 36,
                  color: const Color(0xFF9F1239),
                ),
              ),
              const SizedBox(height: 12),
              Text(msg, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 13.5, fontWeight: FontWeight.w600)),
              if (tabType == 'ACTIVE' && _marketplaceQueue.isNotEmpty) ...[
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: () => _tabController.animateTo(1),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF881337),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                  child: Text('View ${_marketplaceQueue.length} Order in Queue â†’'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(14),
      itemCount: orders.length,
      itemBuilder: (context, index) => _buildOrderCard(orders[index], tabType: tabType),
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> order, {required String tabType}) {
        final orderNum = order['orderNumber'] ?? 'Unknown';
        final status = order['status'] ?? 'UNKNOWN';
        final category = order['categoryName'] ?? 'Instagram Reel';
        final duration = (order['videoDurationSeconds'] is num) ? (order['videoDurationSeconds'] as num).toInt() : 60;
        final price = order['totalPrice'] ?? 280;
        final instructions = order['instructions'] ?? 'Follow client instructions';
        final estMinutes = order['estimatedDeliveryMinutes'] ?? 25;
        final durLabel = '${duration ~/ 60}:${(duration % 60).toString().padLeft(2, '0')}';

        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBF4),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF241914).withValues(alpha: 0.08),
                blurRadius: 14,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Rapido Top Job Header Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: tabType == 'ACTIVE'
                              ? const Color(0xFFFFE4E6)
                              : (tabType == 'REVIEW' ? const Color(0xFFFEF3C7) : const Color(0xFFFCE7F3)),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: tabType == 'ACTIVE'
                                    ? const Color(0xFF9F1239)
                                    : (tabType == 'REVIEW' ? const Color(0xFFB45309) : const Color(0xFF881337)),
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              '${tabType == 'ACTIVE' ? 'EDITING LIVE' : (tabType == 'QUEUE' ? 'NEW REQUEST' : (tabType == 'REVIEW' ? 'IN REVIEW' : 'COMPLETED'))} â€¢ #$orderNum',
                              style: TextStyle(
                                color: tabType == 'ACTIVE'
                                    ? const Color(0xFF9F1239)
                                    : (tabType == 'REVIEW' ? const Color(0xFFB45309) : const Color(0xFF881337)),
                                fontWeight: FontWeight.w800,
                                fontSize: 10.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'â‚¹${price is num ? price.toInt() : price}',
                        style: const TextStyle(color: Color(0xFF881337), fontWeight: FontWeight.w900, fontSize: 20),
                      ),
                      Container(
                        margin: const EdgeInsets.only(top: 2),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: (order['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED'
                              ? const Color(0xFFFEE2E2)
                              : ((order['paymentStatus'] ?? '').toString().toUpperCase() == 'RELEASED' || status == 'COMPLETED'
                                  ? const Color(0xFFDCFCE7)
                                  : const Color(0xFFCCFBF1)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          (order['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED'
                              ? 'DISPUTED'
                              : ((order['paymentStatus'] ?? '').toString().toUpperCase() == 'RELEASED' || status == 'COMPLETED'
                                  ? 'RELEASED'
                                  : 'ESCROW SECURED'),
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w900,
                            color: (order['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED'
                                ? const Color(0xFFB91C1C)
                                : ((order['paymentStatus'] ?? '').toString().toUpperCase() == 'RELEASED' || status == 'COMPLETED'
                                    ? const Color(0xFF15803D)
                                    : const Color(0xFF0F766E)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // 3D Category Studio Video Play Tile (NO Raw UUIDs!)
              Builder(
                builder: (_) {
                  final catThumb = _categoryStudioThumb(category.toString());
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      InkWell(
                        onTap: () => _showAssetPreviewDialog(context, order),
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          width: 82,
                          height: 70,
                          decoration: BoxDecoration(
                            color: catThumb.bg,
                            borderRadius: BorderRadius.circular(16),
                            boxShadow: [
                              BoxShadow(
                                color: catThumb.bg.withValues(alpha: 0.35),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Image.asset(
                                  catThumb.asset,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => Container(color: const Color(0xFF23191E)),
                                ),
                                Container(color: Colors.black.withValues(alpha: 0.24)),
                                Center(
                                  child: Container(
                                    padding: const EdgeInsets.all(7),
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(colors: [Color(0xFFBE123C), Color(0xFF881337)]),
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(color: Colors.black.withValues(alpha: 0.32), blurRadius: 6),
                                      ],
                                    ),
                                    child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 17),
                                  ),
                                ),
                                Positioned(
                                  right: 5,
                                  bottom: 4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.72),
                                      borderRadius: BorderRadius.circular(5),
                                    ),
                                    child: Text(
                                      durLabel,
                                      style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    '$category â€¢ $durLabel Clip',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: Color(0xFF241914), fontWeight: FontWeight.w900, fontSize: 15),
                                  ),
                                ),
                                if (status != 'COMPLETED')
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFE4E6),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Due ${estMinutes}m',
                                      style: const TextStyle(color: Color(0xFF9F1239), fontSize: 10.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Client: ${(order['customerName'] ?? 'Client').toString()}',
                              style: const TextStyle(color: Color(0xFF6E5D53), fontSize: 12, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              instructions,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF4B3D35), fontSize: 12, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),

              if (tabType == 'ACTIVE' || tabType == 'REVIEW') ...[
                const SizedBox(height: 12),
                Builder(
                  builder: (_) {
                    final pct = (order['editProgressPercent'] is num)
                        ? (order['editProgressPercent'] as num).toInt()
                        : (tabType == 'REVIEW' ? 90 : 0);
                    final canTap = status == 'IN_PROGRESS';
                    return Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFFF9F3EC), Color(0xFFF2E9E0)]),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE7DFD8)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                pct >= 75 ? 'EDIT PROGRESS â€¢ $pct% (Watch Party Unlocked)' : 'EDIT PROGRESS â€¢ $pct% (Watch Party at 75%)',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: pct >= 75 ? const Color(0xFF15803D) : const Color(0xFF881337),
                                ),
                              ),
                              if (pct > 0 && pct < 90)
                                const Text(
                                  'Locked ðŸ”’',
                                  style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF6E5D53)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: (pct / 100.0).clamp(0.03, 1.0),
                              minHeight: 5,
                              backgroundColor: const Color(0xFFE7DFD8),
                              color: pct >= 75 ? const Color(0xFF15803D) : const Color(0xFF9F1239),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (final stepPct in [25, 50, 75]) ...[
                                Expanded(
                                  child: InkWell(
                                    onTap: (!canTap || pct >= stepPct)
                                        ? null
                                        : () {
                                            if (stepPct == 50 && pct < 25) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(backgroundColor: Color(0xFF881337), content: Text('Confirm 25% Cuts milestone first!')),
                                              );
                                              return;
                                            }
                                            if (stepPct == 75 && pct < 50) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                const SnackBar(backgroundColor: Color(0xFF881337), content: Text('Confirm 25% & 50% milestones first!')),
                                              );
                                              return;
                                            }
                                            if (stepPct == 75) {
                                              _open75PreviewModal(context, order);
                                            } else {
                                              _confirmMilestoneDialog(context, order, stepPct);
                                            }
                                          },
                                    borderRadius: BorderRadius.circular(8),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(vertical: 5),
                                      decoration: BoxDecoration(
                                        color: pct >= stepPct ? const Color(0xFF881337) : Colors.white,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: pct >= stepPct ? const Color(0xFF881337) : const Color(0xFFD6CEC2),
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (pct >= stepPct) ...[
                                            const Icon(Icons.check_circle_rounded, size: 11, color: Colors.white),
                                            const SizedBox(width: 3),
                                          ],
                                          Text(
                                            stepPct == 75
                                                ? '75% Preview'
                                                : (stepPct == 50 ? '50% Color' : '25% Cuts'),
                                            style: TextStyle(
                                              fontSize: 10.2,
                                              fontWeight: FontWeight.w800,
                                              color: pct >= stepPct ? Colors.white : const Color(0xFF5C4D52),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                if (stepPct != 75) const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],

              _buildVoiceInstructionBar(order),
              if (order['referenceUrl'] != null && order['referenceUrl'].toString().isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildSpecChip(
                  Icons.video_file_outlined,
                  order['referenceUrl'].toString().contains('/api/media/download/')
                      ? 'Reference Video Attached'
                      : 'Reference Link Attached',
                  onTap: () => _showReferenceSheet(context, order['referenceUrl'].toString()),
                  highlight: true,
                ),
              ],

              if (tabType == 'DONE' && order['rating'] != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.amber.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                  child: Row(
                    children: [
                      const Icon(Icons.star, color: Colors.amber, size: 16),
                      const SizedBox(width: 6),
                      Text('${order['rating']} â˜… Client Rating', style: const TextStyle(color: Color(0xFFB45309), fontWeight: FontWeight.bold, fontSize: 12)),
                      const Spacer(),
                      Text(order['reviewFeedback']?.toString() ?? 'Delivered perfectly!', style: const TextStyle(color: Color(0xFF241914), fontSize: 11)),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 12),

              // Actions (Matching Screenshot 1: Watch Party + Client Chat row, then Full-Width Terracotta Upload Draft button)
              if (tabType == 'ACTIVE' || status == 'IN_PROGRESS') ...[
                Builder(
                  builder: (_) {
                    final roomState = _liveRoomStates[orderNum.toString()];
                    final liveSt = (roomState?['liveStreamStatus'] ?? 'IDLE').toString();
                    final reqRole = (roomState?['requestedByRole'] ?? '').toString();
                    final isClientRequest = liveSt == 'REQUESTED' && reqRole == 'CLIENT';
                    final isAlreadyLive = liveSt == 'LIVE';
                    final isMyPending = liveSt == 'REQUESTED' && reqRole == 'EDITOR';
                    final int pct = (order['editProgressPercent'] is num) ? (order['editProgressPercent'] as num).toInt() : 0;
                    final bool previewReady = pct >= 75 || (order['draftVideoUrl'] ?? '').toString().trim().isNotEmpty;

                    return Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              if (!previewReady && !isAlreadyLive && !isClientRequest) {
                                _open75PreviewModal(context, order);
                                return;
                              }
                              if (isClientRequest) {
                                try {
                                  await http.post(
                                    Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/accept-live'),
                                    headers: {'Content-Type': 'application/json'},
                                    body: jsonEncode({'role': 'EDITOR', 'name': widget.editorName, 'controllerRole': 'EDITOR'}),
                                  );
                                } catch (_) {}
                              } else if (!isAlreadyLive && !isMyPending) {
                                try {
                                  await http.post(
                                    Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/request-live'),
                                    headers: {'Content-Type': 'application/json'},
                                    body: jsonEncode({'role': 'EDITOR', 'name': widget.editorName}),
                                  );
                                } catch (_) {}
                              }
                              if (context.mounted) _openLiveSyncRoom(order);
                            },
                            icon: Icon(
                              isClientRequest || isAlreadyLive
                                  ? Icons.sensors_rounded
                                  : (previewReady ? Icons.live_tv_rounded : Icons.lock_clock_rounded),
                              size: 15,
                              color: isClientRequest || isAlreadyLive
                                  ? const Color(0xFF9F1239)
                                  : (previewReady ? const Color(0xFF15803D) : const Color(0xFF6E5D53)),
                            ),
                            label: Text(
                              isClientRequest
                                  ? 'Join Client Live'
                                  : (isAlreadyLive ? 'Live Active' : 'Watch Party'),
                              style: TextStyle(
                                color: isClientRequest || isAlreadyLive
                                    ? const Color(0xFF9F1239)
                                    : (previewReady ? const Color(0xFF15803D) : const Color(0xFF241914)),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: previewReady ? const Color(0xFFECFDF5) : const Color(0xFFFAF6F0),
                              side: BorderSide(
                                color: isClientRequest || isAlreadyLive
                                    ? const Color(0xFF9F1239)
                                    : (previewReady ? const Color(0xFF86EFAC) : const Color(0xFFD6CEC2)),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => OrderChatScreen(
                                    orderNumber: orderNum.toString(),
                                    editorName: widget.editorName,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 15, color: Color(0xFF241914)),
                            label: const Text('Client Chat', style: TextStyle(color: Color(0xFF241914), fontSize: 12, fontWeight: FontWeight.w700)),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFF5EFE6),
                              side: const BorderSide(color: Color(0xFFE0D5C5)),
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Order Workspace & Export Brief',
                          onPressed: () => _showOrderWorkspaceDialog(context, order),
                          icon: const Icon(Icons.space_dashboard_outlined, size: 19, color: Color(0xFF241914)),
                          style: IconButton.styleFrom(
                            backgroundColor: const Color(0xFFF5EFE6),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: const BorderSide(color: Color(0xFFE0D5C5)),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFBE123C), Color(0xFF881337)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF881337).withValues(alpha: 0.30),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton.icon(
                      onPressed: () => _showDeliveryDialog(context, orderNum.toString()),
                      icon: const Icon(Icons.rocket_launch_rounded, size: 17, color: Colors.white),
                      label: const Text('Deliver Edited Video â†’', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        padding: const EdgeInsets.symmetric(vertical: 13.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                    ),
                  ),
                ),
              ] else if (tabType == 'QUEUE') ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _rejectOrder(orderNum.toString()),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF241914),
                          backgroundColor: const Color(0xFFFAF6F0),
                          side: const BorderSide(color: Color(0xFFD6CEC2)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Reject', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton.icon(
                        onPressed: () => _acceptOrder(orderNum.toString()),
                        icon: const Icon(Icons.flash_on_rounded, size: 16, color: Colors.white),
                        label: const Text('Accept & Edit', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF9F1239),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (tabType == 'REVIEW') ...[
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.podcasts_rounded, color: Color(0xFF9F1239), size: 16),
                        label: const Text('Watch Party', style: TextStyle(color: Color(0xFF241914), fontSize: 12, fontWeight: FontWeight.bold)),
                        onPressed: () => _openLiveSyncRoom(order),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: const Color(0xFFFAF6F0),
                          side: const BorderSide(color: Color(0xFFD6CEC2)),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.compare_rounded, color: Color(0xFFB45309), size: 16),
                      label: const Text('Diff', style: TextStyle(color: Color(0xFF241914), fontSize: 12, fontWeight: FontWeight.bold)),
                      onPressed: () => _openBeforeAfterDiff(order),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xFFFAF6F0),
                        side: const BorderSide(color: Color(0xFFD6CEC2)),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    icon: const Icon(Icons.rate_review_rounded, size: 16, color: Colors.white),
                    label: const Text('Open Revision Hub', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF9F1239),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                    onPressed: () => _openTimecodeRevisionHub(order),
                  ),
                ),
              ] else if (tabType == 'DONE') ...[
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFE4E6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: const Text('Delivered & Payout Settled âœ“', style: TextStyle(color: Color(0xFF881337), fontSize: 11.5, fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.video_library_rounded, color: Color(0xFF881337), size: 22),
                      tooltip: 'Preview Final Deliverable',
                      onPressed: () => _showAssetPreviewDialog(context, order),
                    ),
                  ],
                ),
              ],
            ],
          ),
        );
  }

  Widget _buildSpecChip(IconData icon, String text, {VoidCallback? onTap, bool highlight = false}) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: highlight ? const Color(0xFFFFF1F2) : const Color(0xFFFAF6F0),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: highlight ? const Color(0xFFFDA4AF) : const Color(0xFFD6CEC2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: highlight ? const Color(0xFF9F1239) : const Color(0xFF6E5D53)),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: highlight ? const Color(0xFF881337) : const Color(0xFF241914),
              fontSize: 10.5,
              fontWeight: highlight ? FontWeight.bold : FontWeight.w600,
            ),
          ),
          if (highlight) ...[
            const SizedBox(width: 4),
            const Icon(Icons.visibility, size: 9, color: Color(0xFF9F1239)),
          ],
        ],
      ),
    );

    if (onTap != null) {
      return GestureDetector(onTap: onTap, child: chip);
    }
    return chip;
  }
}
