import 'package:flutter/material.dart';

class AppNotificationItem {
  final String id;
  final String title;
  final String message;
  final String time;
  final String type; // 'ORDER', 'REVISION', 'PAYOUT', 'SYSTEM'
  final String? orderNumber;
  bool isRead;

  AppNotificationItem({
    required this.id,
    required this.title,
    required this.message,
    required this.time,
    required this.type,
    this.orderNumber,
    this.isRead = false,
  });
}

class NotificationDrawerWidget extends StatefulWidget {
  final List<AppNotificationItem> notifications;
  final Function(AppNotificationItem) onNotificationTap;
  final VoidCallback onMarkAllRead;
  final VoidCallback onClearAll;

  const NotificationDrawerWidget({
    super.key,
    required this.notifications,
    required this.onNotificationTap,
    required this.onMarkAllRead,
    required this.onClearAll,
  });

  @override
  State<NotificationDrawerWidget> createState() => _NotificationDrawerWidgetState();
}

class _NotificationDrawerWidgetState extends State<NotificationDrawerWidget> {
  String _activeFilter = 'ALL'; // 'ALL', 'ORDER', 'REVISION', 'PAYOUT'

  @override
  Widget build(BuildContext context) {
    final unreadCount = widget.notifications.where((n) => !n.isRead).length;

    final filtered = widget.notifications.where((n) {
      if (_activeFilter == 'ORDER') return n.type == 'ORDER';
      if (_activeFilter == 'REVISION') return n.type == 'REVISION';
      if (_activeFilter == 'PAYOUT') return n.type == 'PAYOUT';
      return true;
    }).toList();

    return Drawer(
      backgroundColor: const Color(0xFFF6F1EC),
      child: SafeArea(
        child: Column(
          children: [
            // Wine Burgundy Drawer Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFF5B122F), Color(0xFF881337)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFDF9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.notifications_active_rounded, color: Color(0xFF881337), size: 19),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Studio Alerts',
                          style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '$unreadCount unread alert${unreadCount == 1 ? '' : 's'}',
                          style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  if (unreadCount > 0)
                    TextButton(
                      onPressed: () {
                        widget.onMarkAllRead();
                        setState(() {});
                      },
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(50, 30)),
                      child: const Text('Read All', style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 11, fontWeight: FontWeight.w800)),
                    ),
                ],
              ),
            ),

            // Filter Chips Bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              color: const Color(0xFFFFFDF9),
              child: Row(
                children: [
                  _buildFilterTab('ALL', 'All'),
                  const SizedBox(width: 6),
                  _buildFilterTab('ORDER', 'Orders'),
                  const SizedBox(width: 6),
                  _buildFilterTab('REVISION', 'Revisions'),
                  const SizedBox(width: 6),
                  _buildFilterTab('PAYOUT', 'Payouts'),
                ],
              ),
            ),

            // Notification List
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.notifications_off_outlined, color: const Color(0xFF8C7A7F).withValues(alpha: 0.6), size: 40),
                          const SizedBox(height: 10),
                          const Text('No alerts in this category', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12)),
                        ],
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      itemCount: filtered.length,
                      separatorBuilder: (context, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        return _buildNotificationCard(item);
                      },
                    ),
            ),

            // Footer
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                color: Color(0xFFFFFDF9),
                border: Border(top: BorderSide(color: Color(0xFFE7DFD8))),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.circle, size: 7, color: Color(0xFF9F1239)),
                      SizedBox(width: 5),
                      Text(
                        'Live Studio Feed: Active',
                        style: TextStyle(color: Color(0xFF881337), fontSize: 10.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  GestureDetector(
                    onTap: () {
                      widget.onClearAll();
                      setState(() {});
                    },
                    child: const Text('Clear All', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 10.5, fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterTab(String key, String label) {
    final active = _activeFilter == key;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _activeFilter = key),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFF881337) : const Color(0xFFF6F1EC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? const Color(0xFF881337) : const Color(0xFFE7DFD8)),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? Colors.white : const Color(0xFF5C4D52),
              fontSize: 10.5,
              fontWeight: active ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationCard(AppNotificationItem item) {
    Color typeColor = const Color(0xFF881337);
    IconData typeIcon = Icons.notifications_rounded;

    if (item.type == 'ORDER') {
      typeColor = const Color(0xFF9F1239);
      typeIcon = Icons.flash_on_rounded;
    } else if (item.type == 'REVISION') {
      typeColor = const Color(0xFFB45309);
      typeIcon = Icons.rate_review_rounded;
    } else if (item.type == 'PAYOUT') {
      typeColor = const Color(0xFF881337);
      typeIcon = Icons.account_balance_wallet_rounded;
    } else if (item.type == 'SYSTEM') {
      typeColor = const Color(0xFF5C4D52);
      typeIcon = Icons.verified_rounded;
    }

    return InkWell(
      onTap: () {
        setState(() => item.isRead = true);
        widget.onNotificationTap(item);
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFDF9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: item.isRead ? const Color(0xFFE7DFD8) : typeColor.withValues(alpha: 0.45),
            width: item.isRead ? 1 : 1.4,
          ),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF1F1619).withValues(alpha: 0.03),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: typeColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Icon(typeIcon, color: typeColor, size: 16),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(
                        child: Text(
                          item.title,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xFF1F1619),
                            fontSize: 12,
                            fontWeight: item.isRead ? FontWeight.w600 : FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(item.time, style: const TextStyle(color: Color(0xFF8C7A7F), fontSize: 9.5)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.message,
                    style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        'Tap to open',
                        style: TextStyle(color: typeColor, fontSize: 9.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.arrow_forward_ios_rounded, color: typeColor, size: 8.5),
                    ],
                  ),
                ],
              ),
            ),
            if (!item.isRead) ...[
              const SizedBox(width: 6),
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: typeColor, shape: BoxShape.circle),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
