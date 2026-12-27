import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'config/api_config.dart';

class CreatorTierPerksScreen extends StatefulWidget {
  final String editorName;
  final String currentTier;
  final double rating;

  const CreatorTierPerksScreen({
    super.key,
    this.editorName = 'Editor',
    this.currentTier = 'PRO',
    this.rating = 4.95,
  });

  @override
  State<CreatorTierPerksScreen> createState() => _CreatorTierPerksScreenState();
}

class _CreatorTierPerksScreenState extends State<CreatorTierPerksScreen> {
  bool _claimedPerfectionistBonus = false;
  bool _isLoading = true;
  late String _tier;
  late double _rating;
  int _completedOrders = 0;
  int _zeroRevisionCompleted = 0;
  int _fiveStarOrders = 0;

  @override
  void initState() {
    super.initState();
    _tier = widget.currentTier;
    _rating = widget.rating;
    _fetchTierProgress();
  }

  Future<void> _fetchTierProgress() async {
    try {
      final enc = Uri.encodeComponent(widget.editorName);
      final profileRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors/name/$enc'))
          .timeout(const Duration(seconds: 6));
      final ordersRes = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/editor/$enc'))
          .timeout(const Duration(seconds: 6));

      if (mounted) {
        setState(() {
          if (profileRes.statusCode == 200) {
            final prof = jsonDecode(profileRes.body);
            _tier = (prof['badge'] ?? widget.currentTier).toString();
            if (prof['rating'] is num) {
              _rating = (prof['rating'] as num).toDouble();
            }
            if (prof['completedOrders'] is num) {
              _completedOrders = (prof['completedOrders'] as num).toInt();
            }
          }
          if (ordersRes.statusCode == 200) {
            final List<dynamic> orders = jsonDecode(ordersRes.body);
            int zeroRev = 0;
            int fiveStar = 0;
            int dbCompleted = 0;
            for (final o in orders) {
              if (o['status'] == 'COMPLETED') {
                dbCompleted++;
                final rev = (o['revisionCount'] is num) ? (o['revisionCount'] as num).toInt() : 0;
                if (rev == 0) zeroRev++;
                final rat = (o['rating'] is num) ? (o['rating'] as num).toInt() : 0;
                if (rat >= 5) fiveStar++;
              }
            }
            if (_completedOrders == 0) _completedOrders = dbCompleted;
            _zeroRevisionCompleted = zeroRev;
            _fiveStarOrders = fiveStar;
          }
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _claimMilestoneReward() {
    setState(() => _claimedPerfectionistBonus = true);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFFFFFDF9),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.stars_rounded, color: Color(0xFFB45309), size: 24),
            SizedBox(width: 8),
            Text('Milestone Bonus Claimed!', style: TextStyle(color: Color(0xFF1F1619), fontSize: 16, fontWeight: FontWeight.w800)),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Zero-revision milestone bonus marked as claimed for your studio.',
              style: TextStyle(color: Color(0xFF5C4D52), fontSize: 13),
            ),
            SizedBox(height: 10),
            Text('Complete eligible zero-revision orders to unlock reward payouts.', style: TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.bold)),
          ],
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF881337),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: const Text('Done', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const int nextTierTarget = 50;
    final double progressRatio = (_completedOrders / nextTierTarget).clamp(0.05, 1.0);
    final int progressPct = ((_completedOrders / nextTierTarget).clamp(0.0, 1.0) * 100).round();
    final bool perfectionistUnlocked = _zeroRevisionCompleted >= 10;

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
                        Text('Partner Tier & Perks', style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 16.5, fontWeight: FontWeight.w800)),
                        Text('Your level progress, fee discounts & milestones', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFFFFFDF9)),
                    onPressed: _fetchTierProgress,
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
                  padding: const EdgeInsets.all(14),
                  children: [
                    // 1. Current Tier Hero Gradient Card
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
                              Flexible(
                                child: Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: const BoxDecoration(
                                        color: Color(0xFFFFFDF9),
                                        shape: BoxShape.circle,
                                      ),
                                      child: const Icon(Icons.workspace_premium_rounded, color: Color(0xFF881337), size: 24),
                                    ),
                                    const SizedBox(width: 12),
                                    Flexible(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _tier,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 17, fontWeight: FontWeight.w900),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${widget.editorName} â€¢ Rating: $_rating â˜…',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11.5, fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
                                child: const Text('Zero Payout Fee', style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 10, fontWeight: FontWeight.w800)),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Divider(color: Colors.white.withValues(alpha: 0.2), height: 1),
                          const SizedBox(height: 12),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Progress to Elite Partner Tier', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 11)),
                              Text('$_completedOrders / $nextTierTarget edits ($progressPct%)', style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 11, fontWeight: FontWeight.w800)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: progressRatio,
                              minHeight: 6,
                              backgroundColor: Colors.white24,
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFFDA4AF)),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    // 2. Active Partner Perks List
                    const Text('YOUR PARTNER BENEFITS', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                    const SizedBox(height: 10),

                    _buildPerkCard(
                      Icons.percent_rounded,
                      'Lower Partner Commission',
                      'Keep more from every completed reel & YouTube short without hidden cuts.',
                      'ACTIVE',
                      const Color(0xFF881337),
                    ),
                    const SizedBox(height: 8),

                    _buildPerkCard(
                      Icons.bolt_rounded,
                      'Instant Zero-Fee UPI Payouts',
                      'Withdraw your settled studio earnings anytime with zero bank transfer charges.',
                      'ACTIVE',
                      const Color(0xFF9F1239),
                    ),
                    const SizedBox(height: 8),

                    _buildPerkCard(
                      Icons.verified_user_rounded,
                      'Priority Order Matching',
                      'Your profile stays prioritized when clients request live instant editors.',
                      'ACTIVE',
                      const Color(0xFFB45309),
                    ),
                    const SizedBox(height: 8),

                    _buildPerkCard(
                      Icons.stars_rounded,
                      'Verified Creator Badge',
                      'Displayed directly next to your studio profile on the client marketplace.',
                      'ACTIVE',
                      const Color(0xFF881337),
                    ),

                    const SizedBox(height: 20),

                    // 3. Milestone Rewards
                    const Text('MILESTONE REWARDS', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                    const SizedBox(height: 10),

                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFDF9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE7DFD8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.military_tech_rounded, color: Color(0xFFB45309), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Perfectionist Streak (+â‚¹500 Bonus)',
                                  style: TextStyle(color: Color(0xFF1F1619), fontSize: 13, fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Zero-revision completed orders: $_zeroRevisionCompleted / 10.',
                                  style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          ElevatedButton(
                            onPressed: (!perfectionistUnlocked || _claimedPerfectionistBonus) ? null : _claimMilestoneReward,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF881337),
                              disabledBackgroundColor: const Color(0xFFF6F1EC),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                              elevation: 0,
                            ),
                            child: Text(
                              _claimedPerfectionistBonus ? 'Claimed' : (perfectionistUnlocked ? 'Claim â‚¹500' : '$_zeroRevisionCompleted/10'),
                              style: TextStyle(
                                color: (!perfectionistUnlocked || _claimedPerfectionistBonus) ? const Color(0xFF8C7A7F) : Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 8),

                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFDF9),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFE7DFD8)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(color: const Color(0xFFFFE4E6), borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.thumb_up_alt_rounded, color: Color(0xFF881337), size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  '5-Star Legend (+â‚¹1,000 Bonus)',
                                  style: TextStyle(color: Color(0xFF1F1619), fontSize: 13, fontWeight: FontWeight.w800),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '5-star rated completed orders: $_fiveStarOrders / 50.',
                                  style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                            decoration: BoxDecoration(color: const Color(0xFFFFE4E6), borderRadius: BorderRadius.circular(8)),
                            child: Text('$_fiveStarOrders/50', style: const TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.w800)),
                          ),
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

  Widget _buildPerkCard(IconData icon, String title, String desc, String badge, Color color) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7DFD8)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: color, size: 20),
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
                      child: Text(title, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w800)),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFFFE4E6), borderRadius: BorderRadius.circular(6)),
                      child: Text(badge, style: const TextStyle(color: Color(0xFF881337), fontSize: 8.5, fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(desc, style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11.5)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
