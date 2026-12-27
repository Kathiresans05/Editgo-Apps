import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'order_chat_screen.dart';
import 'config/api_config.dart';

class ClientChatsInboxScreen extends StatefulWidget {
  final String editorName;
  final List<Map<String, dynamic>> orders;

  const ClientChatsInboxScreen({
    super.key,
    required this.editorName,
    required this.orders,
  });

  @override
  State<ClientChatsInboxScreen> createState() => _ClientChatsInboxScreenState();
}

class _ClientChatsInboxScreenState extends State<ClientChatsInboxScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _selectedFilter = 'ALL'; // ALL, ACTIVE, REVIEW, DONE
  String _searchQuery = '';
  bool _isLoadingMessages = true;

  // orderNumber -> {'text': ..., 'sender': ..., 'time': ..., 'count': ...}
  final Map<String, Map<String, dynamic>> _latestMessageMap = {};

  @override
  void initState() {
    super.initState();
    _fetchAllOrderLastMessages();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchAllOrderLastMessages() async {
    if (widget.orders.isEmpty) {
      if (mounted) setState(() => _isLoadingMessages = false);
      return;
    }
    if (mounted) setState(() => _isLoadingMessages = true);

    await Future.wait(widget.orders.map((ord) async {
      final ordNum = (ord['orderNumber'] ?? '').toString();
      if (ordNum.isEmpty) return;
      try {
        final res = await http.get(
          Uri.parse('${ApiConfig.baseUrl}/api/orders/$ordNum/messages'),
        );
        if (res.statusCode == 200) {
          final List<dynamic> list = jsonDecode(res.body);
          if (list.isNotEmpty) {
            final last = Map<String, dynamic>.from(list.last);
            _latestMessageMap[ordNum] = {
              'text': (last['messageText'] ?? '').toString(),
              'sender': (last['senderName'] ?? last['senderType'] ?? 'User').toString(),
              'time': (last['createdAt'] ?? 'Recent').toString(),
              'count': list.length,
            };
          } else {
            _latestMessageMap[ordNum] = {
              'text': (ord['instructions'] ?? 'Tap to message client').toString(),
              'sender': 'Brief',
              'time': 'New',
              'count': 0,
            };
          }
        }
      } catch (_) {}
    }));

    if (mounted) {
      setState(() => _isLoadingMessages = false);
    }
  }

  List<Map<String, dynamic>> get _openOrders {
    return widget.orders.where((ord) {
      final st = (ord['status'] ?? '').toString().toUpperCase();
      return st != 'COMPLETED' && st != 'CANCELLED';
    }).toList();
  }

  List<Map<String, dynamic>> get _filteredOrders {
    return _openOrders.where((ord) {
      final st = (ord['status'] ?? '').toString().toUpperCase();
      if (_selectedFilter == 'ACTIVE' && st != 'IN_PROGRESS') return false;
      if (_selectedFilter == 'REVIEW' &&
          st != 'DRAFT_SUBMITTED' &&
          st != 'CUSTOMER_REVIEW' &&
          st != 'REVISION_REQUESTED') {
        return false;
      }

      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final cust = (ord['customerName'] ?? '').toString().toLowerCase();
        final num = (ord['orderNumber'] ?? '').toString().toLowerCase();
        final cat = (ord['categoryName'] ?? '').toString().toLowerCase();
        if (!cust.contains(q) && !num.contains(q) && !cat.contains(q)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final items = _filteredOrders;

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
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFFFFFDF9)),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'Client Chats',
                          style: TextStyle(
                            color: Color(0xFFFFFDF9),
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${_openOrders.length} active client conversation${_openOrders.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                            color: Color(0xFFFFE4E6),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFFFFFDF9)),
                    tooltip: 'Refresh Chats',
                    onPressed: _fetchAllOrderLastMessages,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            children: [
              // Search Bar
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() => _searchQuery = v.trim()),
                  style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: 'Search client name, #EDG order or reel...',
                    hintStyle: const TextStyle(color: Color(0xFF8C7A7F), fontSize: 12.5),
                    prefixIcon: const Icon(Icons.search_rounded, color: Color(0xFF881337), size: 20),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close, color: Color(0xFF5C4D52), size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: const Color(0xFFFFFDF9),
                    contentPadding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE7DFD8)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFFE7DFD8)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: const BorderSide(color: Color(0xFF881337), width: 1.4),
                    ),
                  ),
                ),
              ),

              // Filter Chips
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                child: Row(
                  children: [
                    _buildFilterChip('ALL', 'All (${_openOrders.length})'),
                    const SizedBox(width: 8),
                    _buildFilterChip('ACTIVE', 'Editing Live'),
                    const SizedBox(width: 8),
                    _buildFilterChip('REVIEW', 'In Review'),
                  ],
                ),
              ),

              // Chat Thread List
              Expanded(
                child: items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(16),
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFFE4E6),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  Icons.forum_outlined,
                                  color: Color(0xFF9F1239),
                                  size: 36,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                widget.orders.isEmpty
                                    ? 'No client chats yet'
                                    : 'No matching conversations',
                                style: const TextStyle(
                                  color: Color(0xFF1F1619),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                widget.orders.isEmpty
                                    ? 'Accept an order from your Queue to start chatting directly with clients.'
                                    : 'Try clearing your search or switching filters.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        color: const Color(0xFF881337),
                        onRefresh: _fetchAllOrderLastMessages,
                        child: ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
                          itemCount: items.length,
                          itemBuilder: (context, index) => _buildChatCard(items[index]),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final isSelected = _selectedFilter == key;
    return GestureDetector(
      onTap: () => setState(() => _selectedFilter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFF881337) : const Color(0xFFE7DFD8),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: isSelected ? const Color(0xFFFFFDF9) : const Color(0xFF5C4D52),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildChatCard(Map<String, dynamic> ord) {
    final ordNum = (ord['orderNumber'] ?? '').toString();
    final cust = (ord['customerName'] ?? 'Client').toString();
    final cat = (ord['categoryName'] ?? 'Reel').toString();
    final st = (ord['status'] ?? '').toString();
    final price = (ord['totalPrice'] is num) ? (ord['totalPrice'] as num).toInt() : 0;

    final preview = _latestMessageMap[ordNum];
    final lastText = preview != null
        ? '${preview['sender'] == 'Brief' ? '' : '${preview['sender']}: '}${preview['text']}'
        : (_isLoadingMessages ? 'Loading latest messages...' : (ord['instructions'] ?? 'Tap to open client chat').toString());
    final msgCount = (preview?['count'] is int) ? preview!['count'] as int : 0;
    final lastTime = (preview?['time'] ?? '').toString();

    final isLive = st == 'IN_PROGRESS';
    final isReview = st == 'DRAFT_SUBMITTED' || st == 'CUSTOMER_REVIEW' || st == 'REVISION_REQUESTED';

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE7DFD8)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1F1619).withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => OrderChatScreen(
                orderNumber: ordNum,
                editorName: widget.editorName,
              ),
            ),
          ).then((_) => _fetchAllOrderLastMessages());
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: const Color(0xFFFFE4E6),
                    child: Text(
                      cust.isNotEmpty ? cust[0].toUpperCase() : 'C',
                      style: const TextStyle(
                        color: Color(0xFF881337),
                        fontWeight: FontWeight.w900,
                        fontSize: 17,
                      ),
                    ),
                  ),
                  if (isLive)
                    Positioned(
                      right: 1,
                      bottom: 1,
                      child: Container(
                        width: 11,
                        height: 11,
                        decoration: BoxDecoration(
                          color: const Color(0xFFBE123C),
                          shape: BoxShape.circle,
                          border: Border.all(color: const Color(0xFFFFFDF9), width: 2),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  cust,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Color(0xFF1F1619),
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF6F1EC),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '#$ordNum',
                                  style: const TextStyle(
                                    color: Color(0xFF881337),
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (lastTime.isNotEmpty)
                          Text(
                            lastTime,
                            style: const TextStyle(
                              color: Color(0xFF8C7A7F),
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      lastText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF5C4D52),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: isLive
                                ? const Color(0xFFFFE4E6)
                                : (isReview ? const Color(0xFFFEF3C7) : const Color(0xFFF6F1EC)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '$cat â€¢ ${st.replaceAll('_', ' ')}',
                            style: TextStyle(
                              color: isLive
                                  ? const Color(0xFF9F1239)
                                  : (isReview ? const Color(0xFFB45309) : const Color(0xFF5C4D52)),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (msgCount > 0) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF881337),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$msgCount msg${msgCount == 1 ? '' : 's'}',
                              style: const TextStyle(
                                color: Color(0xFFFFFDF9),
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (price > 0)
                          Text(
                            'â‚¹$price',
                            style: const TextStyle(
                              color: Color(0xFF881337),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
