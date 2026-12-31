import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'draft_review_screen.dart';
import 'live_sync_review_room_screen.dart';
import 'online_editors_screen.dart';
import 'order_chat_screen.dart';
import 'services/audio_voice_service.dart';
import 'services/realtime_ws_service.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

class OrderTimelineScreen extends StatefulWidget {
  final Map<String, dynamic> orderData;

  const OrderTimelineScreen({super.key, required this.orderData});

  @override
  State<OrderTimelineScreen> createState() => _OrderTimelineScreenState();
}

class _OrderTimelineScreenState extends State<OrderTimelineScreen> with WidgetsBindingObserver {
  static const _canvasBg = Color(0xFFF6F2EA);
  static const _cardBg = Colors.white;
  static const _innerBg = Color(0xFFEFE9DC);
  static const _border = Color(0xFFE7E0D3);
  static const _ink = Color(0xFF141414);
  static const _muted = Color(0xFF646058);
  static const _accent = Color(0xFF0D0D0D);
  static const _coral = Color(0xFFE11D48);
  static const _coralLight = Color(0xFFFFF1F2);

  late Map<String, dynamic> _order;
  int _remainingSeconds = 0;
  int _acceptSecondsLeft = 0;
  bool _isReassigning = false;
  bool _isCancelling = false;
  bool _expiryRefreshTriggered = false;
  String? _redirectedExpiredKey;
  Timer? _countdownTimer;
  Timer? _pollTimer;
  bool _isRefreshing = false;
  String _liveStreamStatus = 'IDLE';
  String _liveRequestedByRole = '';
  String _liveRequestedByName = '';
  bool _isPlayingVoiceBrief = false;
  RealtimeWsService? _wsService;
  StreamSubscription<Map<String, dynamic>>? _wsSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _order = Map<String, dynamic>.from(widget.orderData);
    _syncRemainingSecondsFromOrder();

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      final isLiveBroadcast = _status == 'MATCHING' && _order['assignmentExpiresAt'] != null;
      if (_status == 'ASSIGNED' || isLiveBroadcast) {
        if (_acceptSecondsLeft > 0) {
          setState(() => _acceptSecondsLeft--);
        } else if (!_expiryRefreshTriggered) {
          _expiryRefreshTriggered = true;
          _refreshOrderFromBackend(silent: true);
        }
      } else if (_isActivelyEditing && _remainingSeconds > 0) {
        setState(() => _remainingSeconds--);
      }
    });

    _refreshOrderFromBackend();
    final orderNum = (_order['orderNumber'] ?? '').toString();
    if (orderNum.isNotEmpty) {
      _wsService = RealtimeWsService(orderNumber: orderNum, role: 'CUSTOMER');
      _wsSub = _wsService!.events.listen(_handleWsEvent);
      _wsService!.connect();
    }
    _startPollTimer();
  }

  void _startPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (mounted) _refreshOrderFromBackend(silent: true);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _pollTimer?.cancel();
      AudioVoiceService.stop();
      if (mounted && _isPlayingVoiceBrief) setState(() => _isPlayingVoiceBrief = false);
    } else if (state == AppLifecycleState.resumed) {
      _wsService?.connect();
      _startPollTimer();
      _refreshOrderFromBackend(silent: true);
    }
  }

  void _handleWsEvent(Map<String, dynamic> ev) {
    if (!mounted) return;
    final type = (ev['type'] ?? '').toString();
    if (type == 'ORDER_UPDATED' && ev['order'] is Map) {
      final fresh = Map<String, dynamic>.from(ev['order']);
      final prevStatus = _status;
      final prevPct = (_order['editProgressPercent'] is num) ? (_order['editProgressPercent'] as num).toInt() : 0;
      setState(() {
        _order = fresh;
        _syncRemainingSecondsFromOrder();
      });
      final newPct = (_order['editProgressPercent'] is num) ? (_order['editProgressPercent'] as num).toInt() : prevPct;
      final ed = (_order['assignedEditorName'] ?? 'Editor').toString();
      final newEta = _order['estimatedDeliveryMinutes'] ?? 15;
      if ((prevStatus == 'ASSIGNED' || prevStatus == 'MATCHING') && _status == 'IN_PROGRESS') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF15803D),
            content: Text('$ed accepted your order! Live editing started.'),
          ),
        );
      } else if (newPct > prevPct && _status == 'IN_PROGRESS') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: newPct >= 75 ? const Color(0xFF15803D) : const Color(0xFF0F172A),
            content: Text(
              newPct >= 75
                  ? '🔥 $ed hit $newPct% & uploaded Preview! Tap Watch Party to play & confirm.'
                  : '🎬 $ed completed $newPct% milestone! Remaining ETA reduced to ~${newEta}m.',
            ),
          ),
        );
      }
      _maybeRedirectOnExpiry();
    } else if (type == 'SYNC_STATE' && ev['payload'] is Map) {
      final room = Map<String, dynamic>.from(ev['payload']);
      setState(() {
        _liveStreamStatus = (room['liveStreamStatus'] ?? _liveStreamStatus).toString();
        _liveRequestedByRole = (room['requestedByRole'] ?? _liveRequestedByRole).toString();
        _liveRequestedByName = (room['requestedByName'] ?? _liveRequestedByName).toString();
      });
    }
  }

  DateTime? _parseServerTime(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return null;
    final hasTz = s.endsWith('Z') || RegExp(r'[+-]\d{2}:\d{2}$').hasMatch(s);
    if (hasTz) {
      return DateTime.tryParse(s)?.toLocal();
    }
    // Render Postgres/Spring Boot stores naive LocalDateTime in UTC; convert to local
    // unless that shifts the timestamp into the future (local IST test server).
    final asUtc = DateTime.tryParse('${s}Z')?.toLocal();
    if (asUtc != null && asUtc.isBefore(DateTime.now().add(const Duration(minutes: 2)))) {
      return asUtc;
    }
    return DateTime.tryParse(s);
  }

  void _syncRemainingSecondsFromOrder() {
    final int estMins = (_order['estimatedDeliveryMinutes'] is num)
        ? (_order['estimatedDeliveryMinutes'] as num).toInt()
        : 20;
    final int totalSecs = estMins * 60;

    final isLiveBroadcast = _status == 'MATCHING' && _order['assignmentExpiresAt'] != null;
    if (_status == 'ASSIGNED' || isLiveBroadcast) {
      final expDt = _parseServerTime(_order['assignmentExpiresAt']?.toString());
      if (expDt != null) {
        final diff = expDt.difference(DateTime.now()).inSeconds;
        _acceptSecondsLeft = diff > 0 ? diff : 0;
      } else {
        _acceptSecondsLeft = 180;
      }
      if (_acceptSecondsLeft > 0) {
        _expiryRefreshTriggered = false;
      }
    } else {
      _acceptSecondsLeft = 0;
      _expiryRefreshTriggered = false;
    }

    if (_isWaitingAcceptance) {
      _remainingSeconds = totalSecs;
      return;
    }

    final acceptedDt = _parseServerTime(_order['acceptedAt']?.toString());
    if (_isActivelyEditing && acceptedDt != null) {
      final elapsed = DateTime.now().difference(acceptedDt).inSeconds;
      final clampedElapsed = elapsed < 0 ? 0 : elapsed;
      final left = totalSecs - clampedElapsed;
      final clampedLeft = left > 0 ? left : 0;
      _remainingSeconds = clampedLeft < totalSecs ? clampedLeft : totalSecs;
      return;
    }

    if (_isActivelyEditing && (_remainingSeconds <= 0 || _remainingSeconds > totalSecs)) {
      _remainingSeconds = totalSecs;
    } else if (_remainingSeconds <= 0 && !_isCompleted && !_isDraftReady && !_isCancelled) {
      _remainingSeconds = totalSecs;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wsSub?.cancel();
    _wsService?.dispose();
    _countdownTimer?.cancel();
    _pollTimer?.cancel();
    AudioVoiceService.stop();
    super.dispose();
  }

  String get _status => (_order['status'] ?? 'MATCHING').toString().toUpperCase();
  bool get _isWaitingAcceptance => _status == 'CREATED' || _status == 'MATCHING' || _status == 'PENDING_MATCH' || _status == 'ASSIGNED';
  bool get _isActivelyEditing => _status == 'IN_PROGRESS' || _status == 'REVISION_REQUESTED';
  bool get _isDraftReady => _status == 'DRAFT_SUBMITTED' || _status == 'CUSTOMER_REVIEW';
  bool get _isCompleted => _status == 'COMPLETED';
  bool get _isCancelled => _status == 'CANCELLED';

  Future<void> _refreshOrderFromBackend({bool silent = false}) async {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    if (orderNum.isEmpty) return;

    if (!silent && mounted) setState(() => _isRefreshing = true);
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        final fresh = Map<String, dynamic>.from(jsonDecode(res.body));
        String liveSt = _liveStreamStatus;
        String liveReqRole = _liveRequestedByRole;
        String liveReqName = _liveRequestedByName;
        try {
          final roomRes = await AuthHttp
              .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room'))
              .timeout(const Duration(seconds: 30));
          if (roomRes.statusCode == 200) {
            final roomData = jsonDecode(roomRes.body);
            liveSt = (roomData['liveStreamStatus'] ?? 'IDLE').toString();
            liveReqRole = (roomData['requestedByRole'] ?? '').toString();
            liveReqName = (roomData['requestedByName'] ?? '').toString();
          }
        } catch (_) {}

        final prevStatus = _status;
        final prevPct = (_order['editProgressPercent'] is num) ? (_order['editProgressPercent'] as num).toInt() : 0;
        if (!mounted) return;
        setState(() {
          _order = fresh;
          _liveStreamStatus = liveSt;
          _liveRequestedByRole = liveReqRole;
          _liveRequestedByName = liveReqName;
          _syncRemainingSecondsFromOrder();
          _isRefreshing = false;
        });
        final newPct = (_order['editProgressPercent'] is num) ? (_order['editProgressPercent'] as num).toInt() : prevPct;
        final ed = (_order['assignedEditorName'] ?? 'Editor').toString();
        final newEta = _order['estimatedDeliveryMinutes'] ?? 15;
        if ((prevStatus == 'ASSIGNED' || prevStatus == 'MATCHING') && _status == 'IN_PROGRESS') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF15803D),
              content: Text('$ed accepted your order! Live editing has started.'),
            ),
          );
        } else if (newPct > prevPct && _status == 'IN_PROGRESS') {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: newPct >= 75 ? const Color(0xFF15803D) : const Color(0xFF0F172A),
              content: Text(
                newPct >= 75
                    ? '🔥 $ed hit $newPct% & uploaded Preview! Tap Watch Party to play & confirm.'
                    : '🎬 $ed completed $newPct% milestone! Remaining ETA reduced to ~${newEta}m.',
              ),
            ),
          );
        }
        _maybeRedirectOnExpiry();
        if (!silent) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF0F172A),
              content: Text('Order updated: ${_friendlyStatusLabel(_status)}'),
              duration: const Duration(seconds: 1),
            ),
          );
        }
      } else if (mounted && !silent) {
        setState(() => _isRefreshing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFDC2626),
            content: Text('Could not refresh order (HTTP ${res.statusCode}). Tap Refresh to retry.'),
          ),
        );
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() => _isRefreshing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFDC2626),
            content: Text(AuthHttp.friendlyError(e)),
          ),
        );
      }
    }
  }

  void _maybeRedirectOnExpiry() {
    if (!mounted) return;
    if (_status != 'MATCHING') return;
    final expiredEd = (_order['expiredEditorName'] ?? '').toString().trim();
    if (expiredEd.isEmpty) return;
    final reason = (_order['assignmentEndReason'] ?? 'EXPIRED').toString().toUpperCase();
    final orderNum = (_order['orderNumber'] ?? '').toString();
    final key = '$orderNum:$expiredEd:$reason';
    if (_redirectedExpiredKey == key) return;
    _redirectedExpiredKey = key;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _status != 'MATCHING') return;
      if (reason == 'REJECTED') {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dlgCtx) => AlertDialog(
            backgroundColor: _cardBg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.person_off_rounded, color: Color(0xFFDC2626), size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$expiredEd Rejected Your Request',
                    style: const TextStyle(color: _ink, fontSize: 15.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: Text(
              '$expiredEd is unavailable for this order right now. Please choose another Editor ID to continue.',
              style: const TextStyle(color: _muted, fontSize: 13, height: 1.4),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dlgCtx);
                  _cancelOrder();
                },
                child: const Text('Cancel Order', style: TextStyle(color: Color(0xFFDC2626))),
              ),
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(dlgCtx);
                  _reassignOrder(mode: 'AUTO');
                },
                child: const Text('Auto-Match'),
              ),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(dlgCtx);
                  _openChooseAnotherEditor(expiredEditor: expiredEd, endReason: reason);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                ),
                child: const Text('Use Another Editor ID'),
              ),
            ],
          ),
        );
      } else {
        _openChooseAnotherEditor(expiredEditor: expiredEd, endReason: reason);
      }
    });
  }

  Future<void> _cancelOrder() async {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    if (orderNum.isEmpty || _isCancelling) return;
    final priceNum = (_order['totalPrice'] is num)
        ? (_order['totalPrice'] as num).toInt()
        : (int.tryParse((_order['totalPrice'] ?? '0').toString()) ?? 0);
    final price = '$priceNum';

    final ok = await showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.55),
      builder: (dlgCtx) => Dialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(14),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFDC2626).withValues(alpha: 0.14),
                            blurRadius: 8,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const Icon(Icons.replay_circle_filled_rounded, color: Color(0xFFDC2626), size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cancel Order #$orderNum?',
                            style: const TextStyle(color: Color(0xFF0F172A), fontSize: 16.5, fontWeight: FontWeight.w900),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Once cancelled, your full amount is refunded automatically.',
                            style: TextStyle(color: Color(0xFF64748B), fontSize: 12, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Refund Amount', style: TextStyle(color: Color(0xFF475569), fontSize: 12.5, fontWeight: FontWeight.w600)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '₹$price (100%)',
                              style: const TextStyle(color: Color(0xFF15803D), fontSize: 12.5, fontWeight: FontWeight.w900),
                            ),
                          ),
                        ],
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10),
                        child: Divider(height: 1, color: Color(0xFFE2E8F0)),
                      ),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Destination', style: TextStyle(color: Color(0xFF475569), fontSize: 12.5, fontWeight: FontWeight.w600)),
                          Row(
                            children: [
                              Icon(Icons.account_balance_wallet_rounded, size: 14, color: Color(0xFF0F766E)),
                              SizedBox(width: 5),
                              Text('EditGo Wallet • Instant', style: TextStyle(color: Color(0xFF0F172A), fontSize: 12.5, fontWeight: FontWeight.w800)),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dlgCtx, false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F172A),
                          side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.3),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Keep Order', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(dlgCtx, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFDC2626),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: Text('Yes, Cancel', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5)),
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
    if (ok != true) return;

    setState(() => _isCancelling = true);
    try {
      final res = await AuthHttp
          .post(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/cancel'))
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      if (res.statusCode == 200) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF0F766E),
            content: Text('Order #$orderNum cancelled • ₹$price refunded to your EditGo Wallet!'),
          ),
        );
        Navigator.pop(context);
      } else {
        String err = 'Cannot cancel once editing has started.';
        try {
          final d = jsonDecode(res.body);
          if (d['error'] != null) err = d['error'].toString();
        } catch (_) {}
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFFDC2626), content: Text(err)),
        );
        setState(() => _isCancelling = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isCancelling = false);
    }
  }

  Future<void> _reassignOrder({String? editorName, required String mode}) async {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    if (orderNum.isEmpty || _isReassigning) return;

    setState(() => _isReassigning = true);
    try {
      final res = await AuthHttp
          .post(
            Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/reassign'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'editorName': editorName ?? '',
              'mode': mode,
            }),
          )
          .timeout(const Duration(seconds: 30));

      if (!mounted) return;
      if (res.statusCode == 200) {
        final updated = Map<String, dynamic>.from(jsonDecode(res.body));
        setState(() {
          _order = updated;
          _expiryRefreshTriggered = false;
          _syncRemainingSecondsFromOrder();
          _isReassigning = false;
        });
        final assigned = (_order['assignedEditorName'] ?? '').toString().trim();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF15803D),
            content: Text(
              assigned.isNotEmpty
                  ? 'Assigned to $assigned • Waiting for acceptance (03:00)'
                  : 'Order opened in Live Editor Marketplace Queue',
            ),
          ),
        );
      } else {
        setState(() => _isReassigning = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Colors.redAccent,
            content: Text('Could not switch editor right now. Refreshing status...'),
          ),
        );
        _refreshOrderFromBackend(silent: true);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isReassigning = false);
      }
    }
  }

  void _openChooseAnotherEditor({String? expiredEditor, String endReason = 'EXPIRED'}) {
    final category = (_order['categoryName'] ?? 'Insta Reels').toString();
    final banner = (expiredEditor != null && expiredEditor.isNotEmpty)
        ? (endReason == 'REJECTED'
            ? '$expiredEditor rejected your request — use another Editor ID'
            : '$expiredEditor didn\'t respond in 3 mins — pick another online editor')
        : null;
    AppNavigation.pushUnique(
      context,
      routeName: 'editors-dir/$category',
      builder: (routeCtx) => OnlineEditorsScreen(
          categoryName: category,
          expiredBannerText: banner,
          onSelectEditor: (editor) {
            final chosenName = (editor['name'] ?? '').toString().trim();
            if (chosenName.isNotEmpty) {
              _reassignOrder(editorName: chosenName, mode: 'CHOOSE');
            }
          },
          onAutoMatchNext: () {
            Navigator.pop(routeCtx);
            _reassignOrder(mode: 'AUTO');
          },
          onCancelOrder: () {
            Navigator.pop(routeCtx);
            _cancelOrder();
          },
        ),
    );
  }

  List<Map<String, String>> _buildLiveSteps() {
    final st = _status;
    final editorName = (_order['assignedEditorName'] ?? 'Assigned Editor').toString();
    final expiredEd = (_order['expiredEditorName'] ?? '').toString().trim();

    final int stage;
    if (st == 'COMPLETED') {
      stage = 4;
    } else if (st == 'DRAFT_SUBMITTED' || st == 'CUSTOMER_REVIEW') {
      stage = 3;
    } else if (st == 'IN_PROGRESS' || st == 'REVISION_REQUESTED') {
      stage = 2;
    } else if (st == 'ASSIGNED') {
      stage = 1;
    } else {
      stage = 0; // CREATED / MATCHING
    }

    String stepStatus(int idx) {
      if (idx < stage) return 'COMPLETED';
      if (idx == stage) return st == 'COMPLETED' ? 'COMPLETED' : 'IN_PROGRESS';
      return 'PENDING';
    }

    final String step2Title;
    final String step2Desc;
    final String step2Time;
    if (stage >= 1) {
      step2Title = 'Editor Assigned ($editorName)';
      step2Desc = stage == 1
          ? 'Waiting for $editorName to accept (${_formatTimer(_acceptSecondsLeft)} left)'
          : '$editorName picked up your footage';
      step2Time = stage > 1 ? 'Done' : 'Waiting Accept';
    } else if (expiredEd.isNotEmpty) {
      step2Title = 'Request Expired ($expiredEd)';
      step2Desc = '$expiredEd did not respond in 3 mins — choose another editor';
      step2Time = 'Expired';
    } else {
      step2Title = 'Matching Verified Editor';
      step2Desc = 'Finding available specialist for ${_order['categoryName'] ?? 'your edit'}';
      step2Time = 'Active';
    }

    return [
      {
        'title': 'Order Placed & Registered',
        'desc': 'Order #${_order['orderNumber']} saved in EditGo studio queue',
        'time': 'Done',
        'status': 'COMPLETED',
      },
      {
        'title': step2Title,
        'desc': step2Desc,
        'time': step2Time,
        'status': stage >= 1 ? stepStatus(1) : 'IN_PROGRESS',
      },
      {
        'title': st == 'REVISION_REQUESTED' ? 'Applying Requested Revisions' : 'Editing & Color Grading Live',
        'desc': '$editorName working on timeline cuts, transitions & audio',
        'time': stage > 2 ? 'Done' : (stage == 2 ? 'In Progress' : 'Next'),
        'status': stepStatus(2),
      },
      {
        'title': 'Draft Ready for Review',
        'desc': 'Watch preview, leave timecode notes or approve 4K export',
        'time': stage > 3 ? 'Approved' : (stage == 3 ? 'Action Needed' : 'Pending'),
        'status': stepStatus(3),
      },
      {
        'title': 'Final 4K Delivery',
        'desc': 'Completed and archived with full commercial rights',
        'time': stage == 4 ? 'Completed' : 'Final Step',
        'status': stepStatus(4),
      },
    ];
  }

  String _formatTimer(int seconds) {
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _friendlyStatusLabel(String status) {
    switch (status.toUpperCase()) {
      case 'CREATED':
      case 'MATCHING':
      case 'PENDING_MATCH':
        return 'Finding Editor';
      case 'ASSIGNED':
        return 'Awaiting Accept';
      case 'IN_PROGRESS':
        return 'Editing Live';
      case 'REVISION_REQUESTED':
        return 'Revising Edit';
      case 'DRAFT_SUBMITTED':
      case 'CUSTOMER_REVIEW':
        return 'Draft Ready';
      case 'COMPLETED':
        return 'Delivered';
      case 'CANCELLED':
        return 'Cancelled';
      default:
        return 'In Studio';
    }
  }

  String _friendlyClipName(String? raw) {
    final val = (raw ?? '').trim();
    if (val.isEmpty) return '—';
    final name = val.split(RegExp(r'[/\\]')).last;
    final uuidRegex = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}(\.[a-zA-Z0-9]+)?$');
    if (uuidRegex.hasMatch(name)) {
      final dot = name.lastIndexOf('.');
      final ext = dot != -1 ? name.substring(dot).toLowerCase() : '.mp4';
      return 'Uploaded Footage ($ext)';
    }
    return name;
  }

  String _formatPrice(dynamic rawPrice) {
    if (rawPrice is num) {
      return rawPrice == rawPrice.toInt() ? rawPrice.toInt().toString() : rawPrice.toStringAsFixed(0);
    }
    final parsed = double.tryParse((rawPrice ?? '0').toString());
    if (parsed != null) {
      return parsed == parsed.toInt() ? parsed.toInt().toString() : parsed.toStringAsFixed(0);
    }
    return (rawPrice ?? 0).toString();
  }

  @override
  Widget build(BuildContext context) {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    final category = (_order['categoryName'] ?? 'Video Edit').toString();
    final price = _formatPrice(_order['totalPrice']);
    final editorName = (_order['assignedEditorName'] ?? 'Matching Editor').toString();
    final steps = _buildLiveSteps();

    return Scaffold(
      backgroundColor: _canvasBg,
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Order #$orderNum', style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
            Text('$category • ${_friendlyStatusLabel(_status)}', style: const TextStyle(color: Color(0xFFF59E0B), fontSize: 11.5, fontWeight: FontWeight.w700)),
          ],
        ),
        actions: [
          IconButton(
            icon: _isRefreshing
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.refresh_rounded, color: Colors.white),
            tooltip: 'Refresh Live Order Status',
            onPressed: () => _refreshOrderFromBackend(),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: _accent,
        onRefresh: () => _refreshOrderFromBackend(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildEtaCard(),
                  if (_isWaitingAcceptance) _buildAcceptanceControlBanner(),
                  if (!_isCompleted && !_isWaitingAcceptance && !_isCancelled) _buildWatchPartyCard(),
                  if (_isDraftReady || _isCompleted) _buildDraftReadyBanner(),
                  const SizedBox(height: 18),
                  _buildTimelineSection(steps),
                  if ((_order['assignedEditorName'] ?? '').toString().trim().isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _buildEditorCard(editorName, orderNum),
                  ],
                  const SizedBox(height: 18),
                  _buildProjectDetailsCard(price),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomActions(),
    );
  }

  Widget _buildEtaCard() {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    final int estMins = (_order['estimatedDeliveryMinutes'] is num)
        ? (_order['estimatedDeliveryMinutes'] as num).toInt()
        : 20;
    final editorName = (_order['assignedEditorName'] ?? '').toString().trim();

    final String headerLabel;
    final String displayText;
    final String subLabel;
    final IconData cardIcon;
    final List<Color> gradientColors;

    final endReason = (_order['assignmentEndReason'] ?? 'EXPIRED').toString().toUpperCase();
    if (_isCancelled) {
      headerLabel = 'ORDER CANCELLED';
      displayText = 'Cancelled';
      subLabel = 'Order #$orderNum cancelled • Amount refunded';
      cardIcon = Icons.cancel_rounded;
      gradientColors = const [Color(0xFF334155), Color(0xFF1E293B)];
    } else if (_isCompleted) {
      headerLabel = 'DELIVERED & APPROVED';
      displayText = 'Completed ✓';
      subLabel = 'Ready for 4K download anytime';
      cardIcon = Icons.verified_rounded;
      gradientColors = const [Color(0xFF0F172A), Color(0xFF14532D)];
    } else if (_isDraftReady) {
      headerLabel = 'DRAFT READY FOR REVIEW';
      displayText = 'Review Now';
      subLabel = '$editorName submitted your edited preview';
      cardIcon = Icons.rate_review_rounded;
      gradientColors = const [Color(0xFF0F172A), Color(0xFF14532D)];
    } else if (_status == 'ASSIGNED') {
      headerLabel = 'WAITING FOR EDITOR ACCEPT';
      displayText = _formatTimer(_acceptSecondsLeft);
      subLabel = editorName.isNotEmpty
          ? '$editorName has ${_formatTimer(_acceptSecondsLeft)} to accept • ~$estMins min delivery'
          : 'Waiting for editor accept • ~$estMins min delivery';
      cardIcon = Icons.hourglass_top_rounded;
      gradientColors = const [Color(0xFF0F172A), Color(0xFF1E293B)];
    } else if (_isWaitingAcceptance) {
      final expiredEd = (_order['expiredEditorName'] ?? '').toString().trim();
      final isBroadcastLive = _status == 'MATCHING' && _order['assignmentExpiresAt'] != null;
      final isBroadcastExpired = _status == 'MATCHING' && endReason == 'BROADCAST_EXPIRED';
      headerLabel = isBroadcastLive
          ? 'MATCHING ONLINE EDITORS'
          : (isBroadcastExpired
              ? 'NO EDITOR CLAIMED IN 3 MINS'
              : (expiredEd.isNotEmpty
                  ? (endReason == 'REJECTED' ? 'EDITOR UNAVAILABLE' : 'REQUEST EXPIRED')
                  : 'FINDING YOUR EDITOR'));
      displayText = isBroadcastLive
          ? _formatTimer(_acceptSecondsLeft)
          : ((expiredEd.isNotEmpty || isBroadcastExpired) ? 'Pick Editor' : '~$estMins mins');
      subLabel = isBroadcastLive
          ? 'Sent to all online verified editors • First to accept starts right away'
          : (isBroadcastExpired
              ? 'Retry matching or pick an editor manually'
              : (expiredEd.isNotEmpty
                  ? (endReason == 'REJECTED'
                      ? '$expiredEd is unavailable — choose another editor'
                      : '$expiredEd didn\'t respond in time — pick another editor')
                  : 'Countdown begins as soon as an editor accepts'));
      cardIcon = isBroadcastLive
          ? Icons.podcasts_rounded
          : ((expiredEd.isNotEmpty || isBroadcastExpired) ? Icons.swap_horiz_rounded : Icons.radar_rounded);
      gradientColors = (expiredEd.isNotEmpty || isBroadcastExpired)
          ? const [Color(0xFF0F172A), Color(0xFF881337)]
          : const [Color(0xFF0F172A), Color(0xFF1E293B)];
    } else {
      final finishingSoon = _remainingSeconds <= 0;
      headerLabel = 'ESTIMATED DELIVERY';
      displayText = finishingSoon ? 'Wrapping Up' : _formatTimer(_remainingSeconds);
      subLabel = editorName.isNotEmpty
          ? (finishingSoon
              ? '$editorName is adding final touches to your video'
              : '$editorName is editing your video live')
          : 'Your video is being edited live in studio';
      cardIcon = Icons.bolt_rounded;
      gradientColors = const [Color(0xFF0F172A), Color(0xFF1E293B)];
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: gradientColors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(color: const Color(0xFF0F172A).withValues(alpha: 0.16), blurRadius: 16, offset: const Offset(0, 6)),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: _coral.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    headerLabel,
                    style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                  ),
                ),
                const SizedBox(height: 10),
                Text(displayText, style: const TextStyle(color: _cardBg, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                const SizedBox(height: 4),
                Text(subLabel, style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 12.5, height: 1.35)),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: _coral.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 4)),
              ],
            ),
            child: Icon(cardIcon, color: _cardBg, size: 28),
          ),
        ],
      ),
    );
  }

  Widget _buildAcceptanceControlBanner() {
    final editorName = (_order['assignedEditorName'] ?? '').toString().trim();
    final expiredEd = (_order['expiredEditorName'] ?? '').toString().trim();
    final endReason = (_order['assignmentEndReason'] ?? '').toString().toUpperCase();
    final isBroadcastLive = _status == 'MATCHING' && _order['assignmentExpiresAt'] != null;
    final isBroadcastExpired = _status == 'MATCHING' && endReason == 'BROADCAST_EXPIRED';
    final isExpiredState = (_status != 'ASSIGNED' && expiredEd.isNotEmpty) || isBroadcastExpired;

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isExpiredState ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isExpiredState ? const Color(0xFFFCA5A5) : const Color(0xFFFCD34D),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isExpiredState ? Icons.timer_off_rounded : (isBroadcastLive ? Icons.podcasts_rounded : Icons.schedule_rounded),
                size: 19,
                color: isExpiredState ? const Color(0xFFDC2626) : const Color(0xFFB45309),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _status == 'ASSIGNED'
                      ? 'Waiting for $editorName (${_formatTimer(_acceptSecondsLeft)} remaining)'
                      : (isBroadcastLive
                          ? 'Broadcasting live to ALL On-Duty Editors (${_formatTimer(_acceptSecondsLeft)} left)'
                          : (isBroadcastExpired
                              ? '3-min broadcast ended with no accept — retry broadcast or pick an editor'
                              : (isExpiredState
                                  ? (endReason == 'REJECTED'
                                      ? '$expiredEd rejected this order — please use another Editor ID'
                                      : '$expiredEd didn\'t accept within 3 mins — Request Expired')
                                  : 'Order is in Live Editor Queue — or pick a specific editor'))),
                  style: TextStyle(
                    color: isExpiredState ? const Color(0xFF991B1B) : const Color(0xFF92400E),
                    fontWeight: FontWeight.bold,
                    fontSize: 12.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isReassigning ? null : _openChooseAnotherEditor,
                  icon: const Icon(Icons.person_search_rounded, size: 16),
                  label: Text(
                    _status == 'ASSIGNED' ? 'Switch Editor' : 'Choose Another Editor',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accent,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isReassigning ? null : () => _reassignOrder(mode: 'AUTO'),
                  icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                  label: const Text(
                    'Auto-Match Next',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: BorderSide(
                      color: isExpiredState ? const Color(0xFFDC2626) : const Color(0xFFD97706),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: (_isCancelling || _isReassigning) ? null : _cancelOrder,
              icon: const Icon(Icons.close_rounded, size: 15, color: Color(0xFFDC2626)),
              label: Text(
                _isCancelling ? 'Refunding...' : 'Cancel Order & Auto-Refund to Wallet',
                style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWatchPartyCard() {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    final customerName = (_order['customerName'] ?? 'Client').toString();
    final editorName = (_order['assignedEditorName'] ?? 'Editor').toString();

    final isEditorInvite = _liveStreamStatus == 'REQUESTED' && _liveRequestedByRole == 'EDITOR';
    final isMyRequest = _liveStreamStatus == 'REQUESTED' && _liveRequestedByRole == 'CLIENT';
    final isLive = _liveStreamStatus == 'LIVE';
    final int progressPct = (_order['editProgressPercent'] is num)
        ? (_order['editProgressPercent'] as num).toInt()
        : (_isDraftReady ? 90 : 0);
    final bool hasPreview = (_order['draftVideoUrl'] ?? '').toString().trim().isNotEmpty;
    final bool watchPartyReady = progressPct >= 75 || _isDraftReady || hasPreview || isLive || isEditorInvite;

    if (!watchPartyReady) {
      return Container(
        margin: const EdgeInsets.only(top: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: _coralLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.lock_clock_rounded, color: _coral, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Live Watch Party unlocks at 75%',
                              style: TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: _coralLight,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              '$progressPct%',
                              style: const TextStyle(color: _coral, fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      const Text(
                        'Once your editor hits 75% & uploads a preview cut, watch and give feedback live together.',
                        style: TextStyle(color: _muted, fontSize: 11.5, height: 1.3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: (progressPct / 100.0).clamp(0.05, 1.0),
                minHeight: 7,
                backgroundColor: _innerBg,
                color: _coral,
              ),
            ),
          ],
        ),
      );
    }

    Future<void> openRoomWithAction(String? action) async {
      if (action != null && orderNum.isNotEmpty) {
        try {
          await AuthHttp.post(
            Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/$action'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'role': 'CLIENT',
              'name': customerName,
              'controllerRole': 'CLIENT',
            }),
          );
        } catch (_) {}
      }
      if (!mounted) return;
      AppNavigation.pushUnique(
        context,
        routeName: 'watch-party/$orderNum',
        builder: (_) => LiveSyncReviewRoomScreen(
          order: _order,
          currentRole: 'CLIENT',
          currentUserName: customerName,
        ),
      ).then((_) => _refreshOrderFromBackend(silent: true));
    }

    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isEditorInvite
            ? const Color(0xFFFFE4E6)
            : (isLive ? const Color(0xFFECFDF5) : _cardBg),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isLive
              ? const Color(0xFF15803D)
              : const Color(0xFFBE123C).withValues(alpha: isEditorInvite ? 0.9 : 0.45),
          width: isEditorInvite || isLive ? 2 : 1.5,
        ),
        boxShadow: [
          BoxShadow(color: const Color(0xFF3E2A1E).withValues(alpha: 0.05), blurRadius: 8, offset: const Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isLive ? const Color(0xFFDCFCE7) : const Color(0xFFFFE4E6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  isLive ? Icons.sensors_rounded : Icons.podcasts_rounded,
                  color: isLive ? const Color(0xFF15803D) : const Color(0xFFBE123C),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEditorInvite
                          ? '🔴 ${_liveRequestedByName.isNotEmpty ? _liveRequestedByName : editorName} invited you to Live Stream!'
                          : (isLive
                              ? '🟢 Live Stream Active Now!'
                              : (isMyRequest
                                  ? '⏳ Waiting for $editorName to Accept Live...'
                                  : '🔴 Live Watch Party & Voice Notes')),
                      style: const TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 13.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isEditorInvite
                          ? 'Tap Accept & Start to watch and chat live together'
                          : (isLive
                              ? 'Both Client & Editor connected — tap Join Live'
                              : 'Request editor to stream live or watch footage together'),
                      style: const TextStyle(color: _muted, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (isEditorInvite) ...[
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => openRoomWithAction('accept-live'),
                    icon: const Icon(Icons.play_circle_fill_rounded, size: 17),
                    label: const Text('Accept & Join Live', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF15803D),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    try {
                      await AuthHttp.post(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/decline-live'));
                    } catch (_) {}
                    _refreshOrderFromBackend(silent: true);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _ink,
                    side: const BorderSide(color: _border),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Decline', style: TextStyle(fontSize: 12)),
                ),
              ] else ...[
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => openRoomWithAction(isLive || isMyRequest ? null : 'request-live'),
                    icon: Icon(isLive ? Icons.sensors_rounded : Icons.podcasts_rounded, size: 16),
                    label: Text(
                      isLive
                          ? 'Join Live Session'
                          : (isMyRequest ? 'Open Waiting Room' : 'Start Live Request'),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isLive ? const Color(0xFF15803D) : const Color(0xFFBE123C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineSection(List<Map<String, String>> steps) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: _border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Live Order Progress', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 3),
          const Text('Real-time updates from your studio editor', style: TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(height: 20),
          ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: steps.length,
            itemBuilder: (context, index) {
              final step = steps[index];
              final isLast = index == steps.length - 1;
              final isCompleted = step['status'] == 'COMPLETED';
              final isInProgress = step['status'] == 'IN_PROGRESS';

              final Color dotColor = isCompleted ? const Color(0xFF16A34A) : (isInProgress ? _coral : _border);
              final Color lineColor = isCompleted ? const Color(0xFF16A34A) : _border;

              Widget dotChild;
              if (isCompleted) {
                dotChild = const Icon(Icons.check, size: 15, color: Color(0xFF16A34A));
              } else if (isInProgress) {
                dotChild = const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: _coral));
              } else {
                dotChild = Text('${index + 1}', style: const TextStyle(fontSize: 11, color: _muted, fontWeight: FontWeight.bold));
              }

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Column(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: dotColor.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                            border: Border.all(color: dotColor, width: 2),
                          ),
                          child: Center(child: dotChild),
                        ),
                        if (!isLast) Expanded(child: Container(width: 2, color: lineColor, margin: const EdgeInsets.symmetric(vertical: 4))),
                      ],
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(bottom: isLast ? 0 : 18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Flexible(
                                  child: Text(
                                    step['title'] ?? '',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: isCompleted || isInProgress ? _ink : _muted),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  step['time'] ?? '',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: isInProgress ? _coral : (isCompleted ? const Color(0xFF16A34A) : _muted)),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(step['desc'] ?? '', style: const TextStyle(fontSize: 12, color: _muted)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEditorCard(String editorName, String orderNum) {
    final initials = editorName.trim().isNotEmpty
        ? editorName.trim().split(' ').map((e) => e.isNotEmpty ? e[0].toUpperCase() : '').take(2).join()
        : 'ED';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: _border)),
      child: Row(
        children: [
          CircleAvatar(
            radius: 23,
            backgroundColor: _ink,
            child: Text(initials, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 15)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(editorName, style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 15)),
                const SizedBox(height: 2),
                Text('Verified Studio Editor • #${_order['orderNumber']}', style: const TextStyle(color: _muted, fontSize: 12)),
              ],
            ),
          ),
          if (!_isCompleted && !_isCancelled)
            OutlinedButton.icon(
              onPressed: () {
                AppNavigation.pushUnique(
                  context,
                  routeName: 'order-chat/$orderNum',
                  builder: (_) => OrderChatScreen(orderNumber: orderNum, editorName: editorName),
                );
              },
              icon: const Icon(Icons.chat_bubble_outline_rounded, size: 15, color: _coral),
              label: const Text('Chat', style: TextStyle(color: _coral, fontWeight: FontWeight.w800)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: _coral),
                backgroundColor: _coralLight,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildProjectDetailsCard(String price) {
    final voiceUrl = (_order['voiceInstructionUrl'] ?? '').toString().trim();
    final voiceDur = (_order['voiceInstructionDurationSeconds'] is num)
        ? (_order['voiceInstructionDurationSeconds'] as num).toInt()
        : 0;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: _cardBg, borderRadius: BorderRadius.circular(18), border: Border.all(color: _border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Order Summary', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _ink)),
          const SizedBox(height: 12),
          _detailRow(Icons.movie_creation_outlined, 'Source Footage', _friendlyClipName(_order['mainVideoFilename']?.toString())),
          _detailRow(Icons.notes_rounded, 'Instructions', (_order['instructions'] ?? '—').toString()),
          if (voiceUrl.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: _innerBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border),
              ),
              child: Row(
                children: [
                  const Icon(Icons.mic_rounded, size: 18, color: _accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Voice Instruction (${voiceDur > 0 ? '${voiceDur}s' : 'Audio'})',
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _ink),
                    ),
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      if (_isPlayingVoiceBrief) {
                        AudioVoiceService.stop();
                        setState(() => _isPlayingVoiceBrief = false);
                      } else {
                        setState(() => _isPlayingVoiceBrief = true);
                        AudioVoiceService.speakOrPlay(
                          text: '',
                          audioUrl: voiceUrl,
                          onEnded: () {
                            if (mounted) setState(() => _isPlayingVoiceBrief = false);
                          },
                        );
                      }
                    },
                    icon: Icon(_isPlayingVoiceBrief ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 16),
                    label: Text(_isPlayingVoiceBrief ? 'Stop' : 'Play', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _isPlayingVoiceBrief ? const Color(0xFF15803D) : _accent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                  ),
                ],
              ),
            ),
          ],
          _detailRow(Icons.payments_rounded, 'Total Price', '₹$price'),
          _detailRow(
            Icons.shield_rounded,
            'Escrow Status',
            (_order['paymentStatus'] ?? 'PAID_HELD').toString().toUpperCase() == 'RELEASED'
                ? 'Released to Editor on Client Approval'
                : ((_order['paymentStatus'] ?? '').toString().toUpperCase() == 'REFUNDED'
                    ? 'Refunded to EditGo Wallet'
                    : ((_order['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED'
                        ? 'Frozen in Dispute (Admin Review)'
                        : 'Held safely in EditGo Escrow until Approve')),
          ),
        ],
      ),
    );
  }

  Widget _detailRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: _innerBg,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: _ink),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: _muted, fontWeight: FontWeight.w600)),
                const SizedBox(height: 1),
                Text(value, style: const TextStyle(fontSize: 13, color: _ink, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomActions() {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    final editorName = (_order['assignedEditorName'] ?? '').toString().trim();
    final customerName = (_order['customerName'] ?? 'Client').toString();
    final int progressPct = (_order['editProgressPercent'] is num)
        ? (_order['editProgressPercent'] as num).toInt()
        : 0;
    final bool hasPreview = (_order['draftVideoUrl'] ?? '').toString().trim().isNotEmpty;
    final bool watchPartyReady = progressPct >= 75 || hasPreview || _liveStreamStatus == 'LIVE' || (_liveStreamStatus == 'REQUESTED' && _liveRequestedByRole == 'EDITOR');

    final String primaryLabel;
    final IconData primaryIcon;
    final VoidCallback onPrimaryTap;

    if (_isDraftReady || _isCompleted) {
      primaryLabel = _isCompleted ? 'View & Download' : 'Review Draft';
      primaryIcon = Icons.rate_review_rounded;
      onPrimaryTap = () {
        AppNavigation.pushUnique(
          context,
          routeName: 'draft-review/$orderNum',
          builder: (_) => DraftReviewScreen(orderData: _order),
        ).then((_) => _refreshOrderFromBackend(silent: true));
      };
    } else if (watchPartyReady && !_isCancelled) {
      primaryLabel = 'Open Watch Party';
      primaryIcon = Icons.podcasts_rounded;
      onPrimaryTap = () {
        AppNavigation.pushUnique(
          context,
          routeName: 'watch-party/$orderNum',
          builder: (_) => LiveSyncReviewRoomScreen(
            order: _order,
            currentRole: 'CLIENT',
            currentUserName: customerName,
          ),
        ).then((_) => _refreshOrderFromBackend(silent: true));
      };
    } else if (editorName.isNotEmpty && !_isWaitingAcceptance && !_isCancelled) {
      primaryLabel = 'Message $editorName';
      primaryIcon = Icons.chat_bubble_outline_rounded;
      onPrimaryTap = () {
        AppNavigation.pushUnique(
          context,
          routeName: 'order-chat/$orderNum',
          builder: (_) => OrderChatScreen(orderNumber: orderNum, editorName: editorName),
        );
      };
    } else {
      primaryLabel = 'Refresh Status';
      primaryIcon = Icons.refresh_rounded;
      onPrimaryTap = () => _refreshOrderFromBackend();
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: const BoxDecoration(color: _cardBg, border: Border(top: BorderSide(color: _border))),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: _ink,
                  side: const BorderSide(color: _border, width: 1.2),
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Back to Home', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: onPrimaryTap,
                icon: Icon(primaryIcon, size: 17),
                label: Text(primaryLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _coral,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDraftReadyBanner() {
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _innerBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF15803D), width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(color: Color(0xFFDCFCE7), shape: BoxShape.circle),
            child: const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF15803D), size: 26),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_isCompleted ? 'Final Master Delivered!' : 'Draft Video Delivered!', style: const TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 14)),
                const SizedBox(height: 2),
                Text(
                  _isCompleted
                      ? (_order['deliveryNotes'] ?? 'Master HD approved & payment released.').toString()
                      : ((_order['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED'
                          ? 'Escrow frozen in dispute — Admin reviewing your report.'
                          : 'Watch preview, approve to unlock HD download (auto-approves in 24h).'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => DraftReviewScreen(orderData: _order)),
              ).then((_) => _refreshOrderFromBackend(silent: true));
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF15803D),
              foregroundColor: _cardBg,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Review', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          ),
        ],
      ),
    );
  }
}
