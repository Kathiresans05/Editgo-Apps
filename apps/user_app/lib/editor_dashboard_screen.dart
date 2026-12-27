import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'order_chat_screen.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class EditorDashboardScreen extends StatefulWidget {
  final String editorName;

  const EditorDashboardScreen({
    super.key,
    this.editorName = 'Editor',
  });

  @override
  State<EditorDashboardScreen> createState() => _EditorDashboardScreenState();
}

class _EditorDashboardScreenState extends State<EditorDashboardScreen> with SingleTickerProviderStateMixin {
  bool _isOnDuty = true;
  bool _isLoading = true;
  List<Map<String, dynamic>> _activeOrders = [];
  Map<String, dynamic>? _incomingAlert;
  int _alertCountdown = 45;
  Timer? _countdownTimer;
  Timer? _pollingTimer;

  late TabController _tabController;

  // Delivery Dialog Controllers
  final TextEditingController _draftUrlController = TextEditingController(text: 'https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ForBiggerBlazes.mp4');
  final TextEditingController _deliveryNotesController = TextEditingController(text: 'Completed with cinematic teal-orange grading, kinetic subtitles, and volume leveling.');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _fetchEditorOrders();

    // Auto poll orders every 8 seconds
    _pollingTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted) _fetchEditorOrders();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _countdownTimer?.cancel();
    _pollingTimer?.cancel();
    _draftUrlController.dispose();
    _deliveryNotesController.dispose();
    super.dispose();
  }

  Future<void> _fetchEditorOrders() async {
    try {
      final res = await AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders/editor/${widget.editorName}'));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _activeOrders = data.map((e) => Map<String, dynamic>.from(e)).toList();
            _isLoading = false;

            // Check if there is an unaccepted MATCHING/ASSIGNED order for this editor
            final matching = _activeOrders.where((o) => o['status'] == 'MATCHING' || o['status'] == 'ASSIGNED').toList();
            if (matching.isNotEmpty && _incomingAlert == null) {
              _triggerIncomingAlert(matching.first);
            }
          });
        }
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _triggerIncomingAlert(Map<String, dynamic> order) {
    setState(() {
      _incomingAlert = order;
      _alertCountdown = 45;
    });

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        if (_alertCountdown > 0) {
          _alertCountdown--;
        } else {
          timer.cancel();
          _rejectOrder(order['orderNumber']);
        }
      });
    });
  }

  Future<void> _acceptOrder(String orderNumber) async {
    _countdownTimer?.cancel();
    setState(() {
      _incomingAlert = null;
    });

    try {
      await AuthHttp.post(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNumber/accept'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.green,
            content: Text('Order $orderNumber Accepted! Added to Active Workbench.'),
          ),
        );
      }
      _fetchEditorOrders();
    } catch (_) {}
  }

  Future<void> _rejectOrder(String orderNumber) async {
    _countdownTimer?.cancel();
    setState(() {
      _incomingAlert = null;
    });

    try {
      await AuthHttp.post(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNumber/reject'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: Colors.orange,
            content: Text('Order $orderNumber passed to next online editor.'),
          ),
        );
      }
      _fetchEditorOrders();
    } catch (_) {}
  }

  Future<void> _deliverDraft(String orderNumber) async {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF191D26),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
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
                    decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Deliver Draft: $orderNumber', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                      child: const Text('READY TO SEND', style: TextStyle(color: Colors.green, fontSize: 10, fontWeight: FontWeight.bold)),
                    )
                  ],
                ),
                const SizedBox(height: 16),
                const Text('Rendered MP4 Draft URL or File:', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: _draftUrlController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF282E3D),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Delivery & Editing Notes for Customer:', style: TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                TextField(
                  controller: _deliveryNotesController,
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                  maxLines: 3,
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: const Color(0xFF282E3D),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () async {
                      Navigator.pop(ctx);
                      try {
                        await AuthHttp.post(
                          Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNumber/deliver'),
                          headers: {'Content-Type': 'application/json'},
                          body: jsonEncode({
                            'draftVideoUrl': _draftUrlController.text.trim(),
                            'deliveryNotes': _deliveryNotesController.text.trim(),
                          }),
                        );

                        // Also send message to chat
                        await AuthHttp.post(
                          Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNumber/messages'),
                          headers: {'Content-Type': 'application/json'},
                          body: jsonEncode({
                            'senderType': 'EDITOR',
                            'senderName': widget.editorName,
                            'messageText': 'Hey! V1 Draft video delivered for review. Let me know if any tweaks needed!',
                          }),
                        );

                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              backgroundColor: Colors.green,
                              content: Text('Draft delivered successfully to Customer!'),
                            ),
                          );
                        }
                        _fetchEditorOrders();
                      } catch (_) {}
                    },
                    icon: const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    label: const Text('Deliver to Customer', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final inProgressOrders = _activeOrders.where((o) => o['status'] == 'IN_PROGRESS' || o['status'] == 'ASSIGNED' || o['status'] == 'MATCHING').toList();
    final reviewOrders = _activeOrders.where((o) => o['status'] == 'DRAFT_SUBMITTED' || o['status'] == 'REVISION_REQUESTED').toList();
    final completedOrders = _activeOrders.where((o) => o['status'] == 'COMPLETED').toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0F1117),
      appBar: AppBar(
        backgroundColor: const Color(0xFF161922),
        elevation: 0,
        title: Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: Colors.orange.shade800,
              child: const Text('AK', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12)),
            ),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(widget.editorName, style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      decoration: BoxDecoration(color: Colors.amber.shade900, borderRadius: BorderRadius.circular(4)),
                      child: const Text('PRO CREATOR', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
                Row(
                  children: [
                    Container(width: 6, height: 6, decoration: BoxDecoration(color: _isOnDuty ? Colors.green : Colors.grey, shape: BoxShape.circle)),
                    const SizedBox(width: 4),
                    Text(_isOnDuty ? 'Online • Accepting Orders' : 'Offline • Busy', style: TextStyle(color: _isOnDuty ? Colors.green : Colors.grey, fontSize: 11)),
                  ],
                ),
              ],
            ),
          ],
        ),
        actions: [
          // On-Duty Switcher
          Switch(
            value: _isOnDuty,
            activeThumbColor: Colors.green,
            onChanged: (val) {
              setState(() => _isOnDuty = val);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  backgroundColor: val ? Colors.green : Colors.grey.shade800,
                  content: Text(val ? 'Status: ONLINE (Receiving live orders)' : 'Status: OFFLINE'),
                  duration: const Duration(seconds: 1),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white70),
            onPressed: _fetchEditorOrders,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.orange,
          labelColor: Colors.orange,
          unselectedLabelColor: Colors.white60,
          tabs: [
            Tab(text: 'Active (${inProgressOrders.length})'),
            Tab(text: 'Review (${reviewOrders.length})'),
            Tab(text: 'Done (${completedOrders.length})'),
          ],
        ),
      ),
      body: Stack(
        children: [
          TabBarView(
            controller: _tabController,
            children: [
              _buildOrdersTab(inProgressOrders, isReview: false),
              _buildOrdersTab(reviewOrders, isReview: true),
              _buildOrdersTab(completedOrders, isDone: true),
            ],
          ),

          // Uber/Swiggy Style Incoming Live Order Alert Banner / Modal
          if (_incomingAlert != null)
            _buildIncomingAlertBanner(),
        ],
      ),
    );
  }

  Widget _buildIncomingAlertBanner() {
    final alert = _incomingAlert!;
    return Positioned(
      bottom: 20,
      left: 16,
      right: 16,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF1E2433),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.orange.shade400, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.orange.withValues(alpha: 0.35),
              blurRadius: 20,
              offset: const Offset(0, 6),
            )
          ],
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
                      decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.2), shape: BoxShape.circle),
                      child: const Icon(Icons.notifications_active, color: Colors.orange, size: 22),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('NEW ORDER REQUEST!', style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 13, letterSpacing: 1)),
                        Text(alert['orderNumber'] ?? 'EDG-NEW', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.timer_outlined, color: Colors.red, size: 14),
                      const SizedBox(width: 4),
                      Text('${_alertCountdown}s', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold, fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.black26, borderRadius: BorderRadius.circular(10)),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Category: ' + (alert['categoryName'] ?? 'Reel'), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      Text('Payout: ₹${alert['totalPrice'] ?? '189'}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 14)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Length: ${alert['videoDurationSeconds'] ?? 30}s', style: const TextStyle(color: Colors.white54, fontSize: 11)),
                      Text('SLA: ${alert['estimatedDeliveryMinutes'] ?? 15} mins', style: const TextStyle(color: Colors.amber, fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _rejectOrder(alert['orderNumber']),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white30),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('Pass', style: TextStyle(color: Colors.white70)),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => _acceptOrder(alert['orderNumber']),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade600,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    ),
                    child: const Text('ACCEPT ORDER', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            )
          ],
        ),
      ),
    );
  }

  Widget _buildOrdersTab(List<Map<String, dynamic>> orders, {bool isReview = false, bool isDone = false}) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: Colors.orange));
    }

    if (orders.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(isDone ? Icons.verified_outlined : Icons.inbox_outlined, size: 48, color: Colors.white24),
            const SizedBox(height: 12),
            Text(isDone ? 'No completed orders yet' : 'No active projects in this queue', style: const TextStyle(color: Colors.white54, fontSize: 14)),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: orders.length,
      itemBuilder: (context, index) {
        final order = orders[index];
        final orderNum = order['orderNumber'] ?? 'EDG-8942';
        final status = order['status'] ?? 'IN_PROGRESS';
        final isRevision = status == 'REVISION_REQUESTED';

        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: const Color(0xFF161922),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: isRevision ? Colors.orange.shade400 : Colors.white12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Text(orderNum, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15)),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: isRevision ? Colors.orange.withValues(alpha: 0.2) : Colors.blue.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isRevision ? 'REVISION REQUESTED' : status,
                          style: TextStyle(color: isRevision ? Colors.orange : Colors.lightBlueAccent, fontSize: 10, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  Text('₹${order['totalPrice'] ?? '189'}', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 14)),
                ],
              ),
              const SizedBox(height: 8),
              Text('${'Category: ' + (order['categoryName'] ?? 'Reel')} • ${order['videoDurationSeconds'] ?? 30}s', style: const TextStyle(color: Colors.white60, fontSize: 12)),
              const SizedBox(height: 4),
              Text('Customer Instructions: ' + (order['instructions'] ?? 'Dynamic cuts, upbeat bgm'), style: const TextStyle(color: Colors.white70, fontSize: 12)),

              if (order['revisionNotes'] != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(color: Colors.orange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: Colors.orange, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text('Customer Revision Note: ' + order['revisionNotes'], style: const TextStyle(color: Colors.orange, fontSize: 11, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 14),
              Row(
                children: [
                  // Chat button
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => OrderChatScreen(
                            orderNumber: orderNum,
                            editorName: widget.editorName,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.chat_bubble_outline, size: 16, color: Colors.orange),
                    label: const Text('Chat', style: TextStyle(color: Colors.orange, fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.orange),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Deliver Draft button
                  if (!isDone)
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _deliverDraft(orderNum),
                        icon: const Icon(Icons.cloud_upload_outlined, size: 16, color: Colors.white),
                        label: Text(isRevision ? 'Upload Re-Draft' : 'Upload Draft Video', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green.shade600,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                      ),
                    ),

                  if (isDone)
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.star, color: Colors.amber, size: 16),
                            const SizedBox(width: 4),
                            Text('${order['rating'] ?? 5}.0 Stars • Completed', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                ],
              )
            ],
          ),
        );
      },
    );
  }
}
