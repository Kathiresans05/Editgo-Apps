import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'order_timeline_screen.dart';
import 'draft_review_screen.dart';
import 'live_sync_review_room_screen.dart';
import 'order_chat_screen.dart';
import 'rapid_studio_screen.dart';
import 'services/realtime_ws_service.dart';
import 'config/api_config.dart';

class MyOrdersScreen extends StatefulWidget {
  final bool embeddedInTab;
  final int initialTabIndex;

  const MyOrdersScreen({
    super.key,
    this.embeddedInTab = false,
    this.initialTabIndex = 0,
  });

  @override
  State<MyOrdersScreen> createState() => _MyOrdersScreenState();
}

class _MyOrdersScreenState extends State<MyOrdersScreen> with SingleTickerProviderStateMixin {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  late TabController _tabController;
  List<Map<String, dynamic>> _allOrders = [];
  String _currentUserName = 'Client';
  bool _isLoading = true;
  late final RealtimeWsService _wsService;
  StreamSubscription<Map<String, dynamic>>? _wsSub;
  final Map<String, int> _lastProgressByOrder = {};

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _wsService = RealtimeWsService(orderNumber: 'GLOBAL', role: 'CUSTOMER');
    _wsSub = _wsService.events.listen((ev) {
      if (!mounted) return;
      if (ev['type'] == 'ORDER_UPDATED') {
        if (ev['order'] is Map) {
          final ord = Map<String, dynamic>.from(ev['order']);
          final ordNum = (ord['orderNumber'] ?? '').toString();
          final pct = (ord['editProgressPercent'] is num) ? (ord['editProgressPercent'] as num).toInt() : 0;
          final prevPct = _lastProgressByOrder[ordNum] ?? 0;
          final st = (ord['status'] ?? '').toString().toUpperCase();
          if (ordNum.isNotEmpty && pct > prevPct && st == 'IN_PROGRESS') {
            _lastProgressByOrder[ordNum] = pct;
            final ed = (ord['assignedEditorName'] ?? 'Editor').toString();
            final eta = ord['estimatedDeliveryMinutes'] ?? 15;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: pct >= 75 ? const Color(0xFF15803D) : const Color(0xFFEA580C),
                content: Text(
                  pct >= 75
                      ? 'ðŸ”¥ #$ordNum hit $pct% Preview! Watch Party unlocked â€” tap to play & confirm.'
                      : 'ðŸŽ¬ #$ordNum: $ed completed $pct% milestone â€¢ ETA reduced to ~${eta}m',
                ),
              ),
            );
          }
        }
        _fetchOrders();
      }
    });
    _wsService.connect();
    _fetchOrders();
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _wsService.dispose();
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _fetchOrders() async {
    try {
      final savedName = await _storage.read(key: 'user_name') ?? 'Client';
      final savedEmail = await _storage.read(key: 'user_email') ?? '';
      final url = savedEmail.isNotEmpty
          ? '${ApiConfig.baseUrl}/api/orders/customer/${Uri.encodeComponent(savedEmail)}'
          : '${ApiConfig.baseUrl}/api/orders';
      final res = await http.get(Uri.parse(url));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _currentUserName = savedName;
            _allOrders = data.map((e) => Map<String, dynamic>.from(e)).toList();
            for (final o in _allOrders) {
              final n = (o['orderNumber'] ?? '').toString();
              final p = (o['editProgressPercent'] is num) ? (o['editProgressPercent'] as num).toInt() : 0;
              if (n.isNotEmpty) _lastProgressByOrder[n] = p;
            }
            _isLoading = false;
          });
        }
      } else {
        if (mounted) setState(() => _isLoading = false);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  ({String asset, Color bg}) _categoryVisual(String category) {
    final t = category.toLowerCase();
    if (t.contains('reel')) return (asset: 'assets/images/cat_reels.jpg', bg: const Color(0xFFF9C80E));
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

  Widget _gradientCta({
    required List<Color> colors,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: colors, begin: Alignment.topLeft, end: Alignment.bottomRight),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: colors.last.withValues(alpha: 0.30),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ElevatedButton.icon(
        onPressed: onPressed,
        icon: Icon(icon, size: 15.5, color: Colors.white),
        label: Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent,
          shadowColor: Colors.transparent,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.symmetric(vertical: 11),
          elevation: 0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ongoing = _allOrders.where((o) => o['status'] != 'COMPLETED' && o['status'] != 'CANCELLED').toList();
    final completed = _allOrders.where((o) => o['status'] == 'COMPLETED').toList();
    final cancelled = _allOrders.where((o) => o['status'] == 'CANCELLED').toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF4F6FA),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(124),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFFB923C), Color(0xFFEA580C)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFEA580C).withValues(alpha: 0.28),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
                  child: Row(
                    children: [
                      if (!widget.embeddedInTab)
                        IconButton(
                          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        )
                      else
                        const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'My Projects & Orders',
                          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18.5, letterSpacing: -0.2),
                        ),
                      ),
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.refresh_rounded, color: Colors.white, size: 20),
                          tooltip: 'Refresh Orders',
                          onPressed: () {
                            setState(() => _isLoading = true);
                            _fetchOrders();
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  margin: const EdgeInsets.fromLTRB(14, 2, 14, 10),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TabBar(
                    controller: _tabController,
                    dividerColor: Colors.transparent,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withValues(alpha: 0.10), blurRadius: 6, offset: const Offset(0, 2)),
                      ],
                    ),
                    labelColor: const Color(0xFFC2410C),
                    unselectedLabelColor: Colors.white,
                    labelStyle: const TextStyle(fontWeight: FontWeight.w900, fontSize: 12),
                    unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
                    tabs: [
                      Tab(height: 34, text: 'Active (${ongoing.length})'),
                      Tab(height: 34, text: 'Completed (${completed.length})'),
                      Tab(height: 34, text: 'Cancelled (${cancelled.length})'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFFEA580C)))
          : TabBarView(
              controller: _tabController,
              children: [
                _buildOrderList(ongoing, tabKind: 'ACTIVE'),
                _buildOrderList(completed, tabKind: 'DONE'),
                _buildOrderList(cancelled, tabKind: 'CANCELLED'),
              ],
            ),
    );
  }

  Widget _buildOrderList(List<Map<String, dynamic>> orders, {required String tabKind}) {
    final isDone = tabKind == 'DONE';
    final isCancelledTab = tabKind == 'CANCELLED';
    if (orders.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: isCancelledTab ? const Color(0xFFFEE2E2) : Colors.orange.shade50,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isCancelledTab
                      ? Icons.cancel_outlined
                      : (isDone ? Icons.check_circle_outline : Icons.movie_filter_outlined),
                  size: 56,
                  color: isCancelledTab ? const Color(0xFFDC2626) : Colors.orange,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isCancelledTab
                    ? 'No cancelled orders'
                    : (isDone ? 'No completed projects yet' : 'No active projects right now'),
                style: const TextStyle(color: Color(0xFF1E293B), fontSize: 16, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                isCancelledTab
                    ? 'Cancelled orders and their instant wallet refunds will appear here.'
                    : (isDone
                        ? 'Once an editor delivers your finalized 4K master, it will appear here.'
                        : 'Start your next Reel or Video edit using Rapid Studio.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _fetchOrders,
      color: Colors.orange,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        itemCount: orders.length,
        itemBuilder: (context, index) {
          final order = orders[index];
          final orderNum = order['orderNumber']?.toString() ?? 'EDG-0000';
          final status = order['status']?.toString() ?? 'IN_PROGRESS';
          final editor = order['assignedEditorName']?.toString() ?? 'EditGo Specialist';
          final price = order['totalPrice']?.toString() ?? '199';
          final category = order['categoryName']?.toString() ?? 'Video Edit';
          final isDraftReady = status == 'DRAFT_SUBMITTED' || status == 'CUSTOMER_REVIEW';

          Color statusBg = Colors.orange.shade50;
          Color statusText = Colors.orange.shade800;
          String statusLabel = 'In Progress';

          switch (status) {
            case 'PENDING_MATCH':
              statusBg = Colors.amber.shade50;
              statusText = Colors.amber.shade800;
              statusLabel = 'Matching Editor';
              break;
            case 'IN_PROGRESS':
              statusBg = Colors.blue.shade50;
              statusText = Colors.blue.shade800;
              statusLabel = 'Editing In Progress';
              break;
            case 'DRAFT_SUBMITTED':
            case 'CUSTOMER_REVIEW':
              statusBg = Colors.purple.shade50;
              statusText = Colors.purple.shade800;
              statusLabel = 'Draft Ready for Review';
              break;
            case 'REVISION_REQUESTED':
              statusBg = Colors.deepOrange.shade50;
              statusText = Colors.deepOrange.shade800;
              statusLabel = 'Revision in Work';
              break;
            case 'COMPLETED':
              statusBg = Colors.green.shade50;
              statusText = Colors.green.shade800;
              statusLabel = 'Delivered & Completed';
              break;
            case 'CANCELLED':
              statusBg = const Color(0xFFFEE2E2);
              statusText = const Color(0xFFDC2626);
              statusLabel = 'Cancelled';
              break;
          }
          final payStatus = (order['paymentStatus'] ?? '').toString().toUpperCase();
          final bool isCancelledOrd = status == 'CANCELLED';
          final bool isCompletedOrd = status == 'COMPLETED';
          final String escrowLabel = payStatus == 'DISPUTED'
              ? 'Disputed'
              : (payStatus == 'REFUNDED' || isCancelledOrd
                  ? 'Refunded to Wallet'
                  : (payStatus == 'RELEASED' || isCompletedOrd ? 'Escrow Released' : 'Escrow Held'));
          final Color escrowColor = payStatus == 'DISPUTED'
              ? const Color(0xFFDC2626)
              : (payStatus == 'REFUNDED' || isCancelledOrd
                  ? const Color(0xFF0F766E)
                  : (payStatus == 'RELEASED' || isCompletedOrd ? const Color(0xFF15803D) : const Color(0xFF0F766E)));

          final catVis = _categoryVisual(category);
          final editorInitials = editor.trim().isNotEmpty
              ? editor.trim().split(' ').where((e) => e.isNotEmpty).map((e) => e[0].toUpperCase()).take(2).join()
              : 'ED';

          return Container(
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Colors.white, Color(0xFFFAFBFD)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: isDraftReady ? const Color(0xFFD8B4FE) : Colors.white,
                width: 1.8,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.07),
                  blurRadius: 16,
                  offset: const Offset(0, 7),
                ),
                BoxShadow(
                  color: catVis.bg.withValues(alpha: 0.09),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                if (isDraftReady) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => DraftReviewScreen(orderData: order)),
                  ).then((_) => _fetchOrders());
                } else {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (context) => OrderTimelineScreen(orderData: order)),
                  ).then((_) => _fetchOrders());
                }
              },
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 3D Category Artwork + Order ID + Status Pill
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: catVis.bg,
                                  borderRadius: BorderRadius.circular(15),
                                  boxShadow: [
                                    BoxShadow(
                                      color: catVis.bg.withValues(alpha: 0.36),
                                      blurRadius: 10,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(15),
                                  child: Image.asset(
                                    catVis.asset,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => const Center(
                                      child: Icon(Icons.movie_creation_rounded, color: Colors.white, size: 22),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      orderNum,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 16,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      category,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                          decoration: BoxDecoration(
                            color: statusBg,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: statusText.withValues(alpha: 0.18)),
                          ),
                          child: Text(
                            statusLabel,
                            style: TextStyle(
                              color: statusText,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // Middle Strip: 3D Editor Orb + Price + Escrow Chip
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [Color(0xFFFB923C), Color(0xFFEA580C)],
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                  ),
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0xFFEA580C).withValues(alpha: 0.25),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: Text(
                                    editorInitials,
                                    style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w900),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 9),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text('Assigned Creator', style: TextStyle(fontSize: 10, color: Color(0xFF64748B), fontWeight: FontWeight.w600)),
                                  Text(
                                    editor,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'â‚¹$price',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              if (!isCancelledOrd)
                                Container(
                                  margin: const EdgeInsets.only(top: 2),
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: escrowColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    escrowLabel,
                                    style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: escrowColor),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Draft Ready Banner (if applicable)
                    if (isDraftReady) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.purple.shade50,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.purple.shade100),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.celebration, color: Colors.purple, size: 20),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Draft preview is ready! Review & approve or request changes.',
                                style: TextStyle(
                                  color: Colors.purple,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            Icon(Icons.arrow_forward_ios, size: 12, color: Colors.purple.shade700),
                          ],
                        ),
                      ),
                    ],
                    if (!isCompletedOrd && !isCancelledOrd) ...[
                      const SizedBox(height: 10),
                      Builder(
                        builder: (_) {
                          final int progressPct = (order['editProgressPercent'] is num)
                              ? (order['editProgressPercent'] as num).toInt()
                              : (isDraftReady ? 90 : 0);
                          final int etaMins = (order['estimatedDeliveryMinutes'] is num)
                              ? (order['estimatedDeliveryMinutes'] as num).toInt()
                              : 15;
                          final bool hasPreview = (order['draftVideoUrl'] ?? '').toString().trim().isNotEmpty;
                          final bool watchPartyUnlocked = progressPct >= 75 || isDraftReady || hasPreview;

                          if (!watchPartyUnlocked) {
                            return Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: const Color(0xFFE2E8F0)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.lock_clock_rounded, size: 15, color: Color(0xFF64748B)),
                                      const SizedBox(width: 7),
                                      Expanded(
                                        child: Text(
                                          'Live Watch Party unlocks at 75% ($progressPct% done â€¢ ~${etaMins}m ETA)',
                                          style: const TextStyle(color: Color(0xFF475569), fontSize: 11.2, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 7),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: LinearProgressIndicator(
                                      value: (progressPct / 100.0).clamp(0.03, 1.0),
                                      minHeight: 5,
                                      backgroundColor: const Color(0xFFE2E8F0),
                                      color: const Color(0xFFEA580C),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          return InkWell(
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => LiveSyncReviewRoomScreen(
                                    order: order,
                                    currentRole: 'CLIENT',
                                    currentUserName: _currentUserName,
                                  ),
                                ),
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFD95D24), Color(0xFFB45309)],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFD95D24).withValues(alpha: 0.24),
                                    blurRadius: 8,
                                    offset: const Offset(0, 3),
                                  ),
                                ],
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(Icons.podcasts_rounded, color: Colors.white, size: 16),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'ðŸ”´ $progressPct% Ready â€¢ Play & Confirm in Live Watch Party',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],

                    const SizedBox(height: 14),

                    // Action Buttons Row (No Live Chat / Watch Party on Cancelled or Completed orders)
                    if (isCancelledOrd) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFECFDF5), Color(0xFFD1FAE5)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(5),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0F766E),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Icon(Icons.account_balance_wallet_rounded, size: 13, color: Colors.white),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'â‚¹$price Credited Back to EditGo Wallet',
                                style: const TextStyle(color: Color(0xFF065F46), fontSize: 12, fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (context) => OrderTimelineScreen(orderData: order)),
                                ).then((_) => _fetchOrders());
                              },
                              icon: const Icon(Icons.receipt_long_rounded, size: 15, color: Color(0xFF475569)),
                              label: const Text('Order Summary', style: TextStyle(color: Color(0xFF0F172A), fontSize: 12.5, fontWeight: FontWeight.w800)),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xFFF8FAFC),
                                side: const BorderSide(color: Color(0xFFCBD5E1)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _gradientCta(
                              colors: const [Color(0xFFFB923C), Color(0xFFEA580C)],
                              icon: Icons.refresh_rounded,
                              label: 'Rebook Edit',
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => RapidStudioScreen(
                                      categoryName: category,
                                      basePrice: int.tryParse(price.split('.').first) ?? 49,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ] else if (isCompletedOrd) ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (context) => OrderTimelineScreen(orderData: order)),
                                ).then((_) => _fetchOrders());
                              },
                              icon: const Icon(Icons.receipt_long_rounded, size: 15, color: Color(0xFF475569)),
                              label: const Text('Order Receipt', style: TextStyle(color: Color(0xFF0F172A), fontSize: 12.5, fontWeight: FontWeight.w800)),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: const Color(0xFFF8FAFC),
                                side: const BorderSide(color: Color(0xFFCBD5E1)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                padding: const EdgeInsets.symmetric(vertical: 11),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _gradientCta(
                              colors: const [Color(0xFF22C55E), Color(0xFF15803D)],
                              icon: Icons.download_rounded,
                              label: 'Download 4K',
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (context) => DraftReviewScreen(orderData: order)),
                                ).then((_) => _fetchOrders());
                              },
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      Row(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) => OrderChatScreen(
                                    orderNumber: orderNum,
                                    editorName: editor,
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16, color: Color(0xFF0F172A)),
                            label: const Text('Chat', style: TextStyle(color: Color(0xFF0F172A), fontSize: 12.5, fontWeight: FontWeight.w800)),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: const Color(0xFFF8FAFC),
                              side: const BorderSide(color: Color(0xFFCBD5E1)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _gradientCta(
                              colors: isDraftReady
                                  ? const [Color(0xFFA855F7), Color(0xFF7E22CE)]
                                  : const [Color(0xFFFB923C), Color(0xFFEA580C)],
                              icon: isDraftReady ? Icons.rate_review_rounded : Icons.timeline_rounded,
                              label: isDraftReady ? 'Review Draft' : 'Track Status',
                              onPressed: () {
                                if (isDraftReady) {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (context) => DraftReviewScreen(orderData: order)),
                                  ).then((_) => _fetchOrders());
                                } else {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(builder: (context) => OrderTimelineScreen(orderData: order)),
                                  ).then((_) => _fetchOrders());
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}