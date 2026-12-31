import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'download/download_helper.dart';
import 'live_sync_review_room_screen.dart';
import 'order_chat_screen.dart';
import 'player/video_player_controller.dart';
import 'player/video_player_widget.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

class DraftReviewScreen extends StatefulWidget {
  final Map<String, dynamic> orderData;

  const DraftReviewScreen({super.key, required this.orderData});

  @override
  State<DraftReviewScreen> createState() => _DraftReviewScreenState();
}

class _DraftReviewScreenState extends State<DraftReviewScreen> with WidgetsBindingObserver {
  static const _canvasBg = Color(0xFFF6F2EA);
  static const _cardBg = Colors.white;
  static const _innerBg = Color(0xFFEFE9DC);
  static const _border = Color(0xFFE7E0D3);
  static const _ink = Color(0xFF141414);
  static const _muted = Color(0xFF646058);
  static const _accent = Color(0xFFE11D48);

  late Map<String, dynamic> _order;
  String _clientName = 'Client';
  bool _isVertical = true;
  bool _isSubmitting = false;
  int _currentSec = 0;
  int _videoDuration = 0;

  late final LiveVideoController _videoController;
  final TextEditingController _timestampController = TextEditingController(text: '0:00');
  final TextEditingController _notesController = TextEditingController();
  String _selectedCategory = 'Captions / Text';

  final List<String> _revisionCategories = [
    'Captions / Text',
    'Audio / Music',
    'Color Grading',
    'Pacing & Cuts',
    'Effects & Transitions',
  ];

  @override
  void initState() {
    super.initState();
    _order = Map<String, dynamic>.from(widget.orderData);
    _videoController = LiveVideoController(
      onDurationKnown: (dur) {
        if (mounted && dur > 0) setState(() => _videoDuration = dur);
      },
      onTimeChanged: (sec) {
        if (mounted && sec != _currentSec) {
          setState(() {
            _currentSec = sec;
            _timestampController.text = _formatSec(sec);
          });
        }
      },
    );
    WidgetsBinding.instance.addObserver(this);
    _loadClientName();
    _refreshLatestOrder();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _videoController.detach();
    }
  }

  String _formatSec(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  Future<void> _loadClientName() async {
    final fromOrder = (_order['customerName'] ?? '').toString().trim();
    if (fromOrder.isNotEmpty) {
      if (mounted) setState(() => _clientName = fromOrder);
      return;
    }
    const storage = FlutterSecureStorage();
    final saved = await storage.read(key: 'user_name') ?? 'Client';
    if (mounted) setState(() => _clientName = saved);
  }

  Future<void> _refreshLatestOrder() async {
    final ordNum = _orderNumber;
    if (ordNum.isEmpty) return;
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$ordNum'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _order = Map<String, dynamic>.from(jsonDecode(res.body));
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _videoController.detach();
    _timestampController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  String get _orderNumber => (_order['orderNumber'] ?? '').toString();
  String get _editorName => (_order['assignedEditorName'] ?? 'Assigned Editor').toString();
  String get _deliveryNotes {
    final raw = (_order['deliveryNotes'] ?? '').toString().trim();
    return raw.isNotEmpty ? raw : 'No delivery notes added by editor.';
  }

  String get _resolvedDraftStreamUrl {
    final draft = (_order['draftVideoUrl'] ?? '').toString().trim();
    final fin = (_order['finalVideoUrl'] ?? '').toString().trim();
    final rawUrl = _isCompleted && fin.isNotEmpty ? fin : draft;
    if (rawUrl.isEmpty) return '';
    final full = rawUrl.startsWith('http') ? rawUrl : '${ApiConfig.baseUrl}$rawUrl';
    return full.replaceFirst('/api/media/download/', '/api/media/stream/');
  }

  String get _resolvedDownloadUrl {
    final stream = _resolvedDraftStreamUrl;
    if (stream.isEmpty) return '';
    return stream.replaceFirst('/api/media/stream/', '/api/media/download/');
  }

  bool get _isCompleted => (_order['status'] ?? '').toString().toUpperCase() == 'COMPLETED';
  bool get _isDisputed => (_order['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED';

  Future<void> _raiseDisputeDialog() async {
    final reasonCtrl = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (dlgCtx) => AlertDialog(
        backgroundColor: _cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.gavel_rounded, color: Color(0xFFDC2626), size: 22),
            SizedBox(width: 8),
            Expanded(child: Text('Raise Escrow Dispute', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.bold))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Raising a dispute pauses auto-release to the editor so EditGo Admin can review your draft & issue a fair refund or resolution.',
              style: TextStyle(fontSize: 12.5, color: _muted, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: 'Explain what went wrong with this delivery...',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dlgCtx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(dlgCtx, reasonCtrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC2626), foregroundColor: Colors.white),
            child: const Text('Submit Dispute'),
          ),
        ],
      ),
    );
    if (submitted == null || submitted.isEmpty) return;
    setState(() => _isSubmitting = true);
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$_orderNumber/dispute'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'reason': submitted}),
      );
      if (res.statusCode == 200 && mounted) {
        setState(() {
          _order = Map<String, dynamic>.from(jsonDecode(res.body));
          _isSubmitting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFFDC2626),
            content: Text('Dispute submitted! Escrow payment frozen pending Admin review.'),
          ),
        );
      } else if (mounted) {
        setState(() => _isSubmitting = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _approveDraft() async {
    int selectedRating = 5;
    final feedbackController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: _cardBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Row(
                children: [
                  Icon(Icons.verified_rounded, color: Color(0xFF15803D), size: 24),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Approve & Finalize',
                      style: TextStyle(color: _ink, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Confirming releases ₹${_order['totalPrice'] ?? 0} from EditGo Escrow to $_editorName & unlocks your Master HD download.',
                      style: const TextStyle(color: _muted, fontSize: 13),
                    ),
                    const SizedBox(height: 14),
                    const Text('Rate Editor Work:', style: TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 13)),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(5, (index) {
                        final star = index + 1;
                        return IconButton(
                          icon: Icon(
                            star <= selectedRating ? Icons.star_rounded : Icons.star_border_rounded,
                            color: const Color(0xFFD97706),
                            size: 32,
                          ),
                          onPressed: () => setDialogState(() => selectedRating = star),
                        );
                      }),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: feedbackController,
                      style: const TextStyle(color: _ink, fontSize: 13),
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: 'Write your genuine review for $_editorName...',
                        hintStyle: const TextStyle(color: _muted, fontSize: 12),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: _border),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel', style: TextStyle(color: _muted)),
                ),
                ElevatedButton.icon(
                  onPressed: () async {
                    if (_isSubmitting) return;
                    final messenger = ScaffoldMessenger.of(this.context);
                    Navigator.pop(dialogCtx);
                    setState(() => _isSubmitting = true);
                    final reviewText = feedbackController.text.trim().isNotEmpty
                        ? feedbackController.text.trim()
                        : 'Approved final video delivery!';
                    bool approvedOk = false;
                    String? errMsg;
                    try {
                      final res = await AuthHttp.post(
                        Uri.parse('${ApiConfig.baseUrl}/api/orders/$_orderNumber/approve'),
                        headers: {'Content-Type': 'application/json'},
                        body: jsonEncode({
                          'rating': selectedRating,
                          'feedback': reviewText,
                        }),
                      );
                      if (res.statusCode == 200 && mounted) {
                        _order = Map<String, dynamic>.from(jsonDecode(res.body));
                        approvedOk = true;
                      } else {
                        errMsg = 'Could not approve order (HTTP ${res.statusCode}). Please retry.';
                      }
                    } catch (e) {
                      errMsg = AuthHttp.friendlyError(e);
                    }

                    if (!mounted) return;
                    setState(() => _isSubmitting = false);
                    if (approvedOk) {
                      _showSuccessSheet();
                    } else {
                      messenger.showSnackBar(
                        SnackBar(
                          backgroundColor: const Color(0xFFDC2626),
                          content: Text(errMsg ?? 'Approval failed. Please try again.'),
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.download_rounded, color: Colors.white, size: 18),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF15803D),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  label: const Text('Approve & Get Master', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showSuccessSheet() {
    final downloadUrl = _resolvedDownloadUrl;
    final fileName = downloadUrl.isNotEmpty
        ? Uri.parse(downloadUrl).pathSegments.last
        : 'EditGo_${_orderNumber}_Master.mp4';

    showModalBottomSheet(
      context: context,
      isDismissible: false,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: const BoxDecoration(
                  color: Color(0xFFDCFCE7),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.check_circle_rounded, color: Color(0xFF15803D), size: 40),
              ),
              const SizedBox(height: 16),
              const Text(
                'Order Completed & Approved!',
                style: TextStyle(color: _ink, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Master video is approved and ready to download directly.',
                textAlign: TextAlign.center,
                style: TextStyle(color: _muted, fontSize: 13),
              ),
              const SizedBox(height: 22),
              if (downloadUrl.isNotEmpty)
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      await UserDownloadHelper.downloadWithUI(
                        context,
                        downloadUrl,
                        fileName,
                        title: 'Downloading Master HD',
                      );
                      if (mounted) {
                        Navigator.pop(context, true);
                      }
                    },
                    icon: const Icon(Icons.download_rounded, color: Colors.white),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _accent,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    label: const Text('Download Master MP4', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.pop(context, true);
                },
                child: const Text('Back to Home', style: TextStyle(color: _muted)),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showRevisionModal() {
    final revCount = (_order['revisionCount'] is num) ? (_order['revisionCount'] as num).toInt() : 0;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: _cardBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
                left: 20,
                right: 20,
                top: 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Expanded(
                          child: Row(
                            children: [
                              Icon(Icons.edit_note_rounded, color: _accent, size: 22),
                              SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  'Request Changes',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFE4E6),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('Revision ${revCount + 1} of 2', style: const TextStyle(color: _accent, fontSize: 11, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text('Change Category:', style: TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _revisionCategories.map((cat) {
                        final isSel = cat == _selectedCategory;
                        return ChoiceChip(
                          label: Text(cat, style: TextStyle(color: isSel ? Colors.white : _ink, fontSize: 12)),
                          selected: isSel,
                          selectedColor: _accent,
                          backgroundColor: _innerBg,
                          onSelected: (val) {
                            if (val) setModalState(() => _selectedCategory = cat);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        const Text('Timestamp Marker:', style: TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w600)),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 80,
                          height: 36,
                          child: TextField(
                            controller: _timestampController,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: _accent, fontWeight: FontWeight.bold, fontSize: 14),
                            decoration: InputDecoration(
                              contentPadding: EdgeInsets.zero,
                              filled: true,
                              fillColor: Colors.white,
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: const BorderSide(color: _border)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text('(from player)', style: TextStyle(color: _muted, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text('What would you like changed?', style: TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _notesController,
                      style: const TextStyle(color: _ink, fontSize: 13),
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: 'e.g. Change subtitle color at ${_timestampController.text}...',
                        hintStyle: const TextStyle(color: _muted, fontSize: 12),
                        filled: true,
                        fillColor: Colors.white,
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _border)),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          if (_isSubmitting) return;
                          final notes = _notesController.text.trim();
                          final messenger = ScaffoldMessenger.of(this.context);
                          final navigator = Navigator.of(this.context);
                          if (notes.isEmpty) {
                            messenger.showSnackBar(
                              const SnackBar(backgroundColor: Colors.redAccent, content: Text('Please enter revision details')),
                            );
                            return;
                          }
                          Navigator.pop(ctx);
                          setState(() => _isSubmitting = true);

                          final fullNotes = '[$_selectedCategory] $notes';
                          bool revisionSent = false;
                          String? errMsg;
                          try {
                            final res = await AuthHttp.post(
                              Uri.parse('${ApiConfig.baseUrl}/api/orders/$_orderNumber/revisions'),
                              headers: {'Content-Type': 'application/json'},
                              body: jsonEncode({
                                'timestampMarker': _timestampController.text.trim(),
                                'revisionNotes': fullNotes,
                              }),
                            );
                            if (res.statusCode == 200) {
                              revisionSent = true;
                              await AuthHttp.post(
                                Uri.parse('${ApiConfig.baseUrl}/api/orders/$_orderNumber/messages'),
                                headers: {'Content-Type': 'application/json'},
                                body: jsonEncode({
                                  'senderType': 'CUSTOMER',
                                  'senderName': _clientName,
                                  'messageText': 'Revision Requested at ${_timestampController.text.trim()}: $fullNotes',
                                }),
                              );
                            } else {
                              errMsg = 'Revision limit reached or request failed (HTTP ${res.statusCode}).';
                            }
                          } catch (e) {
                            errMsg = AuthHttp.friendlyError(e);
                          }

                          if (!mounted) return;
                          setState(() => _isSubmitting = false);
                          if (revisionSent) {
                            messenger.showSnackBar(
                              SnackBar(
                                backgroundColor: _accent,
                                content: Text('Revision assigned to $_editorName!'),
                              ),
                            );
                            navigator.pop(false);
                          } else {
                            messenger.showSnackBar(
                              SnackBar(
                                backgroundColor: const Color(0xFFDC2626),
                                content: Text(errMsg ?? 'Could not submit revision.'),
                              ),
                            );
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _accent,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Submit Revision Request', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final streamUrl = _resolvedDraftStreamUrl;
    final downloadUrl = _resolvedDownloadUrl;
    final revCount = (_order['revisionCount'] is num) ? (_order['revisionCount'] as num).toInt() : 0;
    final versionLabel = 'V${revCount + 1} ${_isCompleted ? 'MASTER' : 'DRAFT'}';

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
          onPressed: () => AppNavigation.popOne(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Flexible(
                  child: Text(
                    'Draft Review',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFE4E6),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(versionLabel, style: const TextStyle(color: Color(0xFFBE123C), fontSize: 9.5, fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            Text(
              '$_orderNumber • ${_order['categoryName'] ?? 'Video Edit'}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFCBD5E1), fontSize: 11),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: TextButton.icon(
              onPressed: () {
                AppNavigation.pushUnique(
                  context,
                  routeName: 'watch-party/$_orderNumber',
                  builder: (context) => LiveSyncReviewRoomScreen(
                    order: _order,
                    currentRole: 'CLIENT',
                    currentUserName: _clientName,
                  ),
                ).then((_) => _refreshLatestOrder());
              },
              icon: const Icon(Icons.podcasts_rounded, color: Colors.white, size: 14),
              label: const Text('Watch Party', style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
              style: TextButton.styleFrom(
                backgroundColor: _accent,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chat_bubble_outline, color: Colors.white),
            tooltip: 'Chat with Editor',
            onPressed: () {
              AppNavigation.pushUnique(
                context,
                routeName: 'order-chat/$_orderNumber',
                builder: (context) => OrderChatScreen(
                  orderNumber: _orderNumber,
                  editorName: _editorName,
                ),
              );
            },
          ),
          IconButton(
            icon: Icon(_isVertical ? Icons.stay_current_portrait : Icons.stay_current_landscape, color: Colors.white70),
            tooltip: 'Toggle Preview Size',
            onPressed: () => setState(() => _isVertical = !_isVertical),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: _accent,
        onRefresh: _refreshLatestOrder,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Real Edited Draft Video Player from Backend
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _cardBg,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: _border),
                        boxShadow: [
                          BoxShadow(color: const Color(0xFF3E2A1E).withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 4)),
                        ],
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                _isCompleted ? 'FINAL MASTER VIDEO' : 'EDITOR DELIVERED DRAFT',
                                style: const TextStyle(color: _accent, fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.6),
                              ),
                              if (_videoDuration > 0)
                                Text(
                                  '${_formatSec(_currentSec)} / ${_formatSec(_videoDuration)}',
                                  style: const TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w600),
                                ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (streamUrl.isNotEmpty)
                            Center(
                              child: SizedBox(
                                width: _isVertical ? 320 : double.infinity,
                                child: LiveVideoPlayerWidget(
                                  key: ValueKey('draft-$streamUrl'),
                                  videoUrl: streamUrl,
                                  height: _isVertical ? 360 : 230,
                                  controller: _videoController,
                                ),
                              ),
                            )
                          else
                            Container(
                              width: double.infinity,
                              height: 200,
                              decoration: BoxDecoration(
                                color: _innerBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: _border),
                              ),
                              alignment: Alignment.center,
                              padding: const EdgeInsets.all(16),
                              child: const Text(
                                'No playable draft video uploaded yet by editor.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: _muted, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                            ),
                          if (_isCompleted && downloadUrl.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Align(
                              alignment: Alignment.centerRight,
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  final fn = Uri.parse(downloadUrl).pathSegments.last;
                                  UserDownloadHelper.downloadWithUI(
                                    context,
                                    downloadUrl,
                                    fn,
                                    title: 'Downloading Master HD',
                                  );
                                },
                                icon: const Icon(Icons.download_rounded, size: 16, color: Colors.white),
                                label: const Text('Download Unlocked HD Master', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D)),
                              ),
                            ),
                          ] else if (streamUrl.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: const Color(0xFFFDE68A)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.lock_rounded, size: 16, color: Color(0xFFB45309)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _isDisputed
                                          ? 'Escrow Under Dispute • Payment paused until Admin reviews.'
                                          : 'Master HD Download unlocks after you Approve & Finish (auto-approves after 24h).',
                                      style: const TextStyle(color: Color(0xFF92400E), fontSize: 11.5, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Editor Note & Delivery Details Card (Live from DB)
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    padding: const EdgeInsets.all(16),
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
                            CircleAvatar(
                              radius: 18,
                              backgroundColor: const Color(0xFFFFE4E6),
                              child: Text(
                                _editorName.split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join(),
                                style: const TextStyle(color: _accent, fontWeight: FontWeight.bold, fontSize: 12),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_editorName, style: const TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 13.5)),
                                  Text(
                                    'Order #$_orderNumber • ${_isCompleted ? 'Delivered' : 'Draft Ready'}',
                                    style: const TextStyle(color: Color(0xFF15803D), fontSize: 11, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDCFCE7),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                _isCompleted ? 'APPROVED' : 'READY TO APPROVE',
                                style: const TextStyle(color: Color(0xFF15803D), fontSize: 10, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Divider(color: _border),
                        const SizedBox(height: 8),
                        const Text('Editor Delivery Notes:', style: TextStyle(color: _ink, fontWeight: FontWeight.bold, fontSize: 12)),
                        const SizedBox(height: 4),
                        Text(
                          _deliveryNotes,
                          style: const TextStyle(color: _muted, fontSize: 12.5, height: 1.4),
                        ),
                      ],
                    ),
                  ),

                  // Revision & Escrow Policy Callout
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _cardBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: _border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.info_outline_rounded, color: _accent, size: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Revisions used: $revCount of 2. Tap Request Changes to mark a timestamp, or Approve to release ₹${_order['totalPrice'] ?? 0} from Escrow.',
                                style: const TextStyle(color: _muted, fontSize: 11.5, height: 1.3),
                              ),
                            ),
                          ],
                        ),
                        if (!_isCompleted && !_isDisputed) ...[
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _isSubmitting ? null : _raiseDisputeDialog,
                              icon: const Icon(Icons.report_problem_outlined, size: 15, color: Color(0xFFDC2626)),
                              label: const Text('Report Issue / Raise Dispute', style: TextStyle(color: Color(0xFFDC2626), fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: _isCompleted
          ? null
          : Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: _cardBg,
                border: Border(top: BorderSide(color: _border)),
              ),
              child: SafeArea(
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _isSubmitting ? null : _showRevisionModal,
                        icon: const Icon(Icons.refresh_rounded, color: _accent, size: 18),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: _accent),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        label: const Text('Request Changes', style: TextStyle(color: _accent, fontWeight: FontWeight.bold, fontSize: 13)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _isSubmitting ? null : _approveDraft,
                        icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF15803D),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        label: const Text('Approve & Get Master', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
