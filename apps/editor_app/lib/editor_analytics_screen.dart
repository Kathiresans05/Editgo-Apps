import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'config/api_config.dart';

class EditorAnalyticsScreen extends StatefulWidget {
  final String editorName;
  final double currentEarnings;

  const EditorAnalyticsScreen({
    super.key,
    this.editorName = 'Editor',
    this.currentEarnings = 0.0,
  });

  @override
  State<EditorAnalyticsScreen> createState() => _EditorAnalyticsScreenState();
}

class _EditorAnalyticsScreenState extends State<EditorAnalyticsScreen> {
  double _monthlyTarget = 50000.0;
  double _earnedThisMonth = 0.0;
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _orders = [];
  Map<String, dynamic>? _profile;

  @override
  void initState() {
    super.initState();
    _earnedThisMonth = widget.currentEarnings;
    _fetchAnalytics();
  }

  Future<void> _fetchAnalytics() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final enc = Uri.encodeComponent(widget.editorName);
      final ordersRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/editor/$enc'))
          .timeout(const Duration(seconds: 6));
      final profileRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors/name/$enc'))
          .timeout(const Duration(seconds: 6));

      if (ordersRes.statusCode == 200) {
        final List<dynamic> rawOrders = jsonDecode(ordersRes.body);
        final orders = rawOrders.map((e) => Map<String, dynamic>.from(e)).toList();
        double completedSum = 0.0;
        for (final o in orders) {
          if (o['status'] == 'COMPLETED') {
            completedSum += (o['totalPrice'] is num)
                ? (o['totalPrice'] as num).toDouble()
                : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
          }
        }
        Map<String, dynamic>? prof;
        if (profileRes.statusCode == 200) {
          prof = jsonDecode(profileRes.body);
        }
        if (mounted) {
          setState(() {
            _orders = orders;
            _profile = prof;
            _earnedThisMonth = completedSum;
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'Backend returned HTTP ${ordersRes.statusCode}';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Cannot connect to backend (localhost:8080)';
        });
      }
    }
  }

  void _editTargetDialog() {
    final controller = TextEditingController(text: _monthlyTarget.toInt().toString());
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFDF9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Set Monthly Earnings Goal', style: TextStyle(color: Color(0xFF1F1619), fontSize: 16, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Choose your monthly target to track progress across all completed edits.', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12)),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              style: const TextStyle(color: Color(0xFF1F1619), fontSize: 14, fontWeight: FontWeight.bold),
              decoration: InputDecoration(
                prefixText: 'â‚¹ ',
                prefixStyle: const TextStyle(color: Color(0xFF881337), fontSize: 14, fontWeight: FontWeight.bold),
                filled: true,
                fillColor: const Color(0xFFF6F1EC),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF881337), width: 1.4)),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF5C4D52))),
          ),
          ElevatedButton(
            onPressed: () {
              final val = double.tryParse(controller.text.trim());
              if (val != null && val > 0) {
                setState(() => _monthlyTarget = val);
              }
              Navigator.pop(ctx);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF881337),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Update Goal', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_monthlyTarget > 0 ? (_earnedThisMonth / _monthlyTarget) : 0.0).clamp(0.0, 1.0);
    final remaining = (_monthlyTarget - _earnedThisMonth).clamp(0.0, double.infinity);

    final completedOrders = _orders.where((o) => o['status'] == 'COMPLETED').toList();
    final activeOrders = _orders.where((o) => o['status'] == 'IN_PROGRESS').toList();
    final reviewOrders = _orders.where((o) => o['status'] == 'DRAFT_SUBMITTED' || o['status'] == 'CUSTOMER_REVIEW' || o['status'] == 'REVISION_REQUESTED').toList();

    double pendingPipeline = 0.0;
    for (final o in [...activeOrders, ...reviewOrders]) {
      pendingPipeline += (o['totalPrice'] is num)
          ? (o['totalPrice'] as num).toDouble()
          : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
    }

    // Average estimated delivery minutes from real orders
    int avgMins = 0;
    if (_orders.isNotEmpty) {
      int sumMins = 0;
      for (final o in _orders) {
        sumMins += (o['estimatedDeliveryMinutes'] is num) ? (o['estimatedDeliveryMinutes'] as num).toInt() : 20;
      }
      avgMins = (sumMins / _orders.length).round();
    }

    // Revision count across real orders
    int totalRevisions = 0;
    for (final o in _orders) {
      totalRevisions += (o['revisionCount'] is num) ? (o['revisionCount'] as num).toInt() : 0;
    }
    final avgRevisions = _orders.isNotEmpty ? (totalRevisions / _orders.length).toStringAsFixed(1) : '0.0';

    // Real weekday earnings breakdown from completed orders createdAt
    final Map<int, double> dayTotals = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 6: 0, 7: 0};
    for (final o in completedOrders) {
      final price = (o['totalPrice'] is num)
          ? (o['totalPrice'] as num).toDouble()
          : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
      final dt = DateTime.tryParse(o['createdAt']?.toString() ?? '');
      final weekday = dt?.weekday ?? DateTime.now().weekday;
      dayTotals[weekday] = (dayTotals[weekday] ?? 0) + price;
    }
    final double maxDayVal = dayTotals.values.fold<double>(0.0, (prev, el) => el > prev ? el : prev);

    // Real category distribution
    final Map<String, int> catCounts = {};
    for (final o in _orders) {
      final cat = (o['categoryName'] ?? 'Video Edit').toString();
      catCounts[cat] = (catCounts[cat] ?? 0) + 1;
    }
    final sortedCats = catCounts.entries.toList()..sort((a, b) => b.value.compareTo(a.value));

    // Real client ratings & feedback
    final ratedOrders = _orders
        .where((o) => o['rating'] != null || (o['reviewFeedback'] != null && o['reviewFeedback'].toString().trim().isNotEmpty))
        .toList();
    final ratingVal = (_profile?['rating'] ?? 5.0).toString();
    final reviewCount = (_profile?['reviewCount'] ?? ratedOrders.length).toString();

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
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Earnings & Insights', style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 16.5, fontWeight: FontWeight.w800)),
                        Text('Monthly target, speed & client ratings', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFFFFFDF9), size: 20),
                    tooltip: 'Refresh',
                    onPressed: _fetchAnalytics,
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_calendar_rounded, color: Color(0xFFFFFDF9), size: 20),
                    tooltip: 'Set Monthly Goal',
                    onPressed: _editTargetDialog,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF881337)))
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
                  children: [
                    if (_errorMessage != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEE2E2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.cloud_off_rounded, color: Color(0xFFB91C1C), size: 18),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(_errorMessage!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12, fontWeight: FontWeight.w600)),
                            ),
                            TextButton(onPressed: _fetchAnalytics, child: const Text('Retry')),
                          ],
                        ),
                      ),

                    // 1. Monthly Earnings Target Card
                    Container(
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF881337), Color(0xFFBE123C)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(color: const Color(0xFF881337).withValues(alpha: 0.22), blurRadius: 12, offset: const Offset(0, 4)),
                        ],
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'THIS MONTH\'S EARNINGS',
                                    style: TextStyle(color: Color(0xFFFECDD3), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    crossAxisAlignment: CrossAxisAlignment.baseline,
                                    textBaseline: TextBaseline.alphabetic,
                                    children: [
                                      Text(
                                        'â‚¹${_earnedThisMonth.toInt()}',
                                        style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 28, fontWeight: FontWeight.w900),
                                      ),
                                      Text(
                                        ' / â‚¹${_monthlyTarget.toInt()} goal',
                                        style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 13, fontWeight: FontWeight.w600),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox(
                                    width: 52,
                                    height: 52,
                                    child: CircularProgressIndicator(
                                      value: progress,
                                      backgroundColor: Colors.white24,
                                      color: const Color(0xFFFDA4AF),
                                      strokeWidth: 5,
                                    ),
                                  ),
                                  Text(
                                    '${(progress * 100).toInt()}%',
                                    style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 11, fontWeight: FontWeight.w800),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: progress.clamp(0.03, 1.0),
                              minHeight: 7,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFDA4AF)),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Text(
                                  pendingPipeline > 0
                                      ? 'â‚¹${pendingPipeline.toInt()} currently in progress / review'
                                      : 'â‚¹${remaining.toInt()} remaining to hit goal',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11.5, fontWeight: FontWeight.w700),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '${completedOrders.length} settled',
                                style: const TextStyle(color: Color(0xFFFECDD3), fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 2. Clean 2x2 KPI Grid
                    Row(
                      children: [
                        Expanded(
                          child: _buildKpiCard(
                            Icons.speed_rounded,
                            'Delivery Speed',
                            _orders.isEmpty ? 'N/A' : '$avgMins mins',
                            'Across ${_orders.length} order${_orders.length == 1 ? '' : 's'}',
                            const Color(0xFF881337),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildKpiCard(
                            Icons.verified_rounded,
                            'Completed Edits',
                            '${completedOrders.length}',
                            '${activeOrders.length} live â€¢ ${reviewOrders.length} review',
                            const Color(0xFF9F1239),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _buildKpiCard(
                            Icons.star_rounded,
                            'Client Rating',
                            '$ratingVal â˜…',
                            '$reviewCount review${reviewCount == '1' ? '' : 's'}',
                            const Color(0xFFB45309),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _buildKpiCard(
                            Icons.replay_rounded,
                            'Avg. Revisions',
                            '$avgRevisions / edit',
                            '$totalRevisions total revisions',
                            const Color(0xFF5C4D52),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 14),

                    // 3. Weekly Earnings Chart
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFDF9),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE7DFD8)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('THIS WEEK\'S EARNINGS', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
                              Text('â‚¹${_earnedThisMonth.toInt()} total', style: const TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w800)),
                            ],
                          ),
                          if (maxDayVal <= 0)
                            const Padding(
                              padding: EdgeInsets.only(top: 6),
                              child: Text(
                                'Daily bars update automatically as clients approve & settle your edits.',
                                style: TextStyle(color: Color(0xFF8C7A7F), fontSize: 11),
                              ),
                            ),
                          const SizedBox(height: 14),
                          SizedBox(
                            height: 105,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                _buildBar('Mon', dayTotals[1] ?? 0, maxDayVal),
                                _buildBar('Tue', dayTotals[2] ?? 0, maxDayVal),
                                _buildBar('Wed', dayTotals[3] ?? 0, maxDayVal),
                                _buildBar('Thu', dayTotals[4] ?? 0, maxDayVal),
                                _buildBar('Fri', dayTotals[5] ?? 0, maxDayVal),
                                _buildBar('Sat', dayTotals[6] ?? 0, maxDayVal),
                                _buildBar('Sun', dayTotals[7] ?? 0, maxDayVal),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 4. Top Edit Styles
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFDF9),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE7DFD8)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('TOP EDIT STYLES', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
                          const SizedBox(height: 12),
                          if (sortedCats.isEmpty)
                            const Text('No orders completed yet.', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12))
                          else
                            ...sortedCats.take(5).map((entry) {
                              final ratio = _orders.isNotEmpty ? (entry.value / _orders.length) : 0.0;
                              final pct = (ratio * 100).round();
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: _buildCategoryRow(
                                  entry.key,
                                  ratio,
                                  '$pct% (${entry.value} order${entry.value == 1 ? '' : 's'})',
                                  const Color(0xFF9F1239),
                                ),
                              );
                            }),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 5. Recent Client Reviews
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFDF9),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFE7DFD8)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('RECENT CLIENT REVIEWS', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
                              Row(
                                children: [
                                  const Icon(Icons.star_rounded, color: Color(0xFFD97706), size: 16),
                                  const SizedBox(width: 4),
                                  Text('$ratingVal ($reviewCount)', style: const TextStyle(color: Color(0xFF1F1619), fontSize: 11.5, fontWeight: FontWeight.w800)),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (ratedOrders.isEmpty)
                            const Text('No client reviews submitted yet.', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12))
                          else
                            ...ratedOrders.take(5).map((o) {
                              final fb = (o['reviewFeedback'] ?? 'Rated ${o['rating']}â˜…').toString();
                              final ordNum = (o['orderNumber'] ?? '').toString();
                              final cust = (o['customerName'] ?? 'Client').toString();
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFF6F1EC),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('$cust â€¢ #$ordNum', style: const TextStyle(color: Color(0xFF1F1619), fontSize: 11.5, fontWeight: FontWeight.w800)),
                                        Text('${o['rating'] ?? 5} â˜…', style: const TextStyle(color: Color(0xFFB45309), fontSize: 11.5, fontWeight: FontWeight.w800)),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text('"$fb"', style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 12)),
                                  ],
                                ),
                              );
                            }),
                        ],
                      ),
                    ),

                    const SizedBox(height: 20),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildKpiCard(IconData icon, String title, String value, String sub, Color accent) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7DFD8)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: accent, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(value, style: const TextStyle(color: Color(0xFF1F1619), fontSize: 19, fontWeight: FontWeight.w900)),
          const SizedBox(height: 2),
          Text(sub, style: const TextStyle(color: Color(0xFF8C7A7F), fontSize: 10.5)),
        ],
      ),
    );
  }

  Widget _buildBar(String day, double value, double maxVal) {
    final ratio = maxVal > 0 ? (value / maxVal).clamp(0.08, 1.0) : 0.08;
    final isPeak = value > 0 && value >= maxVal;
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          value > 0 ? 'â‚¹${value.toInt()}' : 'â€”',
          style: TextStyle(color: isPeak ? const Color(0xFF881337) : const Color(0xFF8C7A7F), fontSize: 9.5, fontWeight: isPeak ? FontWeight.w800 : FontWeight.normal),
        ),
        const SizedBox(height: 4),
        Container(
          width: 24,
          height: 60 * ratio,
          decoration: BoxDecoration(
            color: value <= 0
                ? const Color(0xFFE7DFD8)
                : (isPeak ? const Color(0xFF881337) : const Color(0xFFFB7185)),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
        const SizedBox(height: 6),
        Text(day, style: TextStyle(color: isPeak ? const Color(0xFF1F1619) : const Color(0xFF5C4D52), fontSize: 10.5, fontWeight: isPeak ? FontWeight.w800 : FontWeight.w500)),
      ],
    );
  }

  Widget _buildCategoryRow(String title, double ratio, String label, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(child: Text(title, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF1F1619), fontSize: 12, fontWeight: FontWeight.w700))),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w800)),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 6,
            backgroundColor: const Color(0xFFE7DFD8),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
