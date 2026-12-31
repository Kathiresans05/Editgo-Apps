import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'auth_screen.dart';
import 'my_orders_screen.dart';
import 'online_editors_screen.dart';
import 'rapid_studio_screen.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class UserProfileScreen extends StatefulWidget {
  final bool embeddedInTab;
  final void Function(int navIndex)? onSwitchTab;

  const UserProfileScreen({
    super.key,
    this.embeddedInTab = false,
    this.onSwitchTab,
  });

  @override
  State<UserProfileScreen> createState() => _UserProfileScreenState();
}

class _UserProfileScreenState extends State<UserProfileScreen> {
  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  bool _isLoading = true;
  String _name = '';
  String _email = '';
  int _totalOrders = 0;
  int _activeOrders = 0;
  int _completedOrders = 0;
  int _cancelledOrders = 0;
  double _totalSpent = 0.0;
  double _walletBalance = 0.0;
  double _escrowHeldTotal = 0.0;
  List<Map<String, dynamic>> _walletTransactions = [];
  int _onlineEditorsCount = 0;
  List<Map<String, dynamic>> _promos = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRealProfile();
  }

  Future<void> _loadRealProfile() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final token = await _storage.read(key: 'jwt_token');
      final savedName = await _storage.read(key: 'user_name') ?? '';
      final savedEmail = await _storage.read(key: 'user_email') ?? '';

      String email = savedEmail;
      String name = savedName;

      if (token != null && token.isNotEmpty) {
        final meRes = await AuthHttp.get(
          Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 30));

        if (meRes.statusCode == 200) {
          final me = jsonDecode(meRes.body);
          name = (me['name'] ?? name).toString();
          email = (me['email'] ?? email).toString();
          await _storage.write(key: 'user_name', value: name);
          await _storage.write(key: 'user_email', value: email);
        } else if (meRes.statusCode == 401 || meRes.statusCode == 403) {
          await _logout();
          return;
        }
      }

      int total = 0;
      int active = 0;
      int completed = 0;
      int cancelled = 0;
      double spent = 0.0;

      if (email.isNotEmpty) {
        final ordersRes = await AuthHttp
            .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/customer/${Uri.encodeComponent(email)}'))
            .timeout(const Duration(seconds: 30));
        if (ordersRes.statusCode == 200) {
          final List<dynamic> list = jsonDecode(ordersRes.body);
          total = list.length;
          for (final o in list) {
            final st = (o['status'] ?? '').toString();
            if (st == 'COMPLETED') {
              completed++;
              spent += (o['totalPrice'] is num)
                  ? (o['totalPrice'] as num).toDouble()
                  : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
            } else if (st == 'CANCELLED') {
              cancelled++;
            } else {
              active++;
            }
          }
        }
      }

      int onlineCount = _onlineEditorsCount;
      List<Map<String, dynamic>> livePromos = _promos;
      try {
        final extra = await Future.wait([
          AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/editors')).timeout(const Duration(seconds: 30)),
          AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/promos')).timeout(const Duration(seconds: 30)),
        ]);
        if (extra[0].statusCode == 200) {
          final eds = jsonDecode(extra[0].body) as List;
          onlineCount = eds.where((e) => e['isOnline'] != false).length;
        }
        if (extra[1].statusCode == 200) {
          final pList = jsonDecode(extra[1].body) as List;
          livePromos = pList.map((e) => Map<String, dynamic>.from(e)).toList();
        }
      } catch (_) {}

      double walletBal = _walletBalance;
      double escrowHeld = _escrowHeldTotal;
      List<Map<String, dynamic>> walletTxns = _walletTransactions;
      if (email.isNotEmpty) {
        try {
          final wRes = await AuthHttp
              .get(Uri.parse('${ApiConfig.baseUrl}/api/wallet/user/${Uri.encodeComponent(email)}'))
              .timeout(const Duration(seconds: 30));
          if (wRes.statusCode == 200) {
            final wData = jsonDecode(wRes.body);
            walletBal = (wData['balance'] is num) ? (wData['balance'] as num).toDouble() : walletBal;
            escrowHeld = (wData['escrowHeldTotal'] is num) ? (wData['escrowHeldTotal'] as num).toDouble() : escrowHeld;
            if (wData['transactions'] is List) {
              walletTxns = (wData['transactions'] as List).map((e) => Map<String, dynamic>.from(e)).toList();
            }
          }
        } catch (_) {}
      }

      if (mounted) {
        setState(() {
          _name = name;
          _email = email;
          _totalOrders = total;
          _activeOrders = active;
          _completedOrders = completed;
          _cancelledOrders = cancelled;
          _totalSpent = spent;
          _walletBalance = walletBal;
          _escrowHeldTotal = escrowHeld;
          _walletTransactions = walletTxns;
          _onlineEditorsCount = onlineCount;
          _promos = livePromos;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Cannot fetch profile from backend (${ApiConfig.baseUrl}).';
        });
      }
    }
  }

  Future<void> _editNameDialog() async {
    final controller = TextEditingController(text: _name);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update Profile Name', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Full Name / Channel Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (updated == null || updated.isEmpty) return;

    try {
      final token = await _storage.read(key: 'jwt_token');
      final res = await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
        headers: {
          'Content-Type': 'application/json',
          if (token != null) 'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'name': updated}),
      );
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final newName = (data['name'] ?? updated).toString();
        await _storage.write(key: 'user_name', value: newName);
        if (mounted) {
          setState(() => _name = newName);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: Color(0xFF16A34A), content: Text('Profile name updated!')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: Colors.redAccent, content: Text('Failed to update profile')),
        );
      }
    }
  }

  void _openPromoOffersSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Active Promo Offers', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
              const SizedBox(height: 4),
              const Text('Tap any promo code to apply instantly in Rapid Studio.', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              const SizedBox(height: 14),
              if (_promos.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No active promo codes right now.', style: TextStyle(color: Color(0xFF64748B))),
                )
              else
                ..._promos.map((p) {
                  final code = (p['code'] ?? 'EDITGO50').toString();
                  final disc = (p['discountAmount'] is num) ? (p['discountAmount'] as num).toInt() : 50;
                  final minOrd = (p['minOrderAmount'] is num) ? (p['minOrderAmount'] as num).toInt() : 150;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFFECDD3)),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(color: const Color(0xFF0F172A), borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.local_offer_rounded, color: Colors.white, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$code • Flat ₹$disc OFF', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13.5, color: Color(0xFF0F172A))),
                              Text('Valid on orders above ₹$minOrd', style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B))),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => RapidStudioScreen(
                                  categoryName: 'Insta Reels',
                                  basePrice: 25,
                                  initialPromoCode: code,
                                ),
                              ),
                            );
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F172A),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: const Text('Apply', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  void _openHelpSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('EditGo Creator Protection', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
              const SizedBox(height: 12),
              _helpRow(Icons.account_balance_wallet_rounded, const Color(0xFF0F172A), 'EditGo Escrow Protection', 'Order funds stay safely held with EditGo and release to the editor only after you approve.'),
              _helpRow(Icons.timer_rounded, const Color(0xFFD97706), '3-Min Auto Reassign & Instant Refund', 'If an editor misses accepting within 3 mins, pick another editor or cancel for an instant wallet refund.'),
              _helpRow(Icons.live_tv_rounded, const Color(0xFFE11D48), 'Live Watch Party & Voice Notes', 'Review drafts frame-by-frame live with your editor & drop timestamp voice feedback.'),
              _helpRow(Icons.verified_user_rounded, const Color(0xFF16A34A), 'Master Download Unlock & Disputes', 'High-res download unlocks after Approve; raise a Dispute anytime before approval for Admin review.'),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _helpRow(IconData icon, Color color, String title, String sub) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: Color(0xFF0F172A))),
                const SizedBox(height: 2),
                Text(sub, style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B), height: 1.3)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _logout() async {
    await _storage.deleteAll();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cleanName = _name.trim().isEmpty ? 'Creator Account' : _name.trim();
    final displayName = '${cleanName[0].toUpperCase()}${cleanName.substring(1)}';
    final initials = cleanName.split(' ').where((e) => e.isNotEmpty).map((e) => e[0].toUpperCase()).take(2).join();

    return Scaffold(
      backgroundColor: const Color(0xFFF6F2EA),
      appBar: AppBar(
        automaticallyImplyLeading: !widget.embeddedInTab,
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
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('My Profile', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
            Text('CREATOR ACCOUNT & WALLET', style: TextStyle(color: Color(0xFFF59E0B), fontSize: 9, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
          ],
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: Color(0xFFF59E0B)),
            tooltip: 'Refresh',
            onPressed: _loadRealProfile,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF0F172A)))
          : RefreshIndicator(
              color: const Color(0xFF0F172A),
              onRefresh: _loadRealProfile,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                children: [
                  if (_error != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEE2E2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                    ),
                  // 1. VIBRANT CREATOR HERO CARD (Zero raw enum exposure)
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F172A), Color(0xFFBE123C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF0F172A).withValues(alpha: 0.28),
                          blurRadius: 14,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 2),
                          ),
                          child: CircleAvatar(
                            radius: 30,
                            backgroundColor: const Color(0xFFFFF1F2),
                            child: Text(
                              initials.isEmpty ? 'U' : initials,
                              style: const TextStyle(color: Color(0xFFBE123C), fontWeight: FontWeight.w900, fontSize: 22),
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: Colors.white),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _email,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFFFFE4E6)),
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.verified_rounded, color: Color(0xFF86EFAC), size: 13),
                                    SizedBox(width: 5),
                                    Text(
                                      'Verified Creator',
                                      style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: Colors.white),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        InkWell(
                          onTap: _editNameDialog,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.edit_rounded, color: Color(0xFFBE123C), size: 14),
                                SizedBox(width: 4),
                                Text('Edit', style: TextStyle(color: Color(0xFFBE123C), fontSize: 11.5, fontWeight: FontWeight.w800)),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 2. COLORFUL TINTED 2x2 KPI STATS
                  Row(
                    children: [
                      Expanded(
                        child: _statCard(
                          label: 'Total Orders',
                          value: '$_totalOrders',
                          icon: Icons.receipt_long_rounded,
                          accent: const Color(0xFFD97706),
                          bgTint: const Color(0xFFFFFBEB),
                          borderTint: const Color(0xFFFDE68A),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _statCard(
                          label: 'In Progress',
                          value: '$_activeOrders',
                          icon: Icons.timelapse_rounded,
                          accent: const Color(0xFF0F172A),
                          bgTint: const Color(0xFFFFF1F2),
                          borderTint: const Color(0xFFFECDD3),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _statCard(
                          label: 'Completed',
                          value: '$_completedOrders',
                          icon: Icons.verified_rounded,
                          accent: const Color(0xFF16A34A),
                          bgTint: const Color(0xFFECFDF5),
                          borderTint: const Color(0xFFA7F3D0),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _statCard(
                          label: 'Total Spent',
                          value: '₹${_totalSpent.toInt()}',
                          icon: Icons.payments_rounded,
                          accent: const Color(0xFFE11D48),
                          bgTint: const Color(0xFFFFF1F2),
                          borderTint: const Color(0xFFFECDD3),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // 2.5 EDITGO ESCROW WALLET CARD
                  _buildEditGoWalletCard(),
                  const SizedBox(height: 16),

                  // 3. QUICK RAPID STUDIO CTA CARD
                  InkWell(
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const RapidStudioScreen(categoryName: 'Insta Reels', basePrice: 25)),
                      );
                    },
                    borderRadius: BorderRadius.circular(18),
                    child: Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: const Color(0xFFE11D48),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.bolt_rounded, color: Colors.white, size: 22),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Start a New Rapid Edit', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
                                Text(
                                  '$_onlineEditorsCount ${_onlineEditorsCount == 1 ? 'editor' : 'editors'} online • 20m fast delivery',
                                  style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11.5, fontWeight: FontWeight.w600),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                            child: const Text('Book →', style: TextStyle(color: Color(0xFFBE123C), fontSize: 11.5, fontWeight: FontWeight.w900)),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 4. CREATOR MENU & ACTIONS
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      children: [
                        _menuTile(
                          icon: Icons.receipt_long_rounded,
                          iconColor: const Color(0xFF0F172A),
                          title: 'My Video Orders',
                          subtitle: '$_totalOrders total • $_activeOrders active right now',
                          badgeText: _activeOrders > 0 ? '$_activeOrders Live' : null,
                          badgeColor: const Color(0xFF0F172A),
                          onTap: () {
                            if (widget.onSwitchTab != null) {
                              widget.onSwitchTab!(2);
                            } else {
                              Navigator.push(context, MaterialPageRoute(builder: (_) => const MyOrdersScreen()));
                            }
                          },
                        ),
                        const Divider(height: 1),
                        _menuTile(
                          icon: Icons.cancel_schedule_send_rounded,
                          iconColor: const Color(0xFFDC2626),
                          title: 'Cancelled Orders & Refunds',
                          subtitle: '$_cancelledOrders cancelled orders • Track auto-refunds',
                          badgeText: _cancelledOrders > 0 ? '$_cancelledOrders Cancelled' : null,
                          badgeColor: const Color(0xFFDC2626),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (_) => const MyOrdersScreen(initialTabIndex: 2)),
                            ).then((_) => _loadRealProfile());
                          },
                        ),
                        const Divider(height: 1),
                        _menuTile(
                          icon: Icons.people_alt_rounded,
                          iconColor: const Color(0xFF16A34A),
                          title: 'Browse Verified Editors',
                          subtitle: '$_onlineEditorsCount online now for instant edits',
                          onTap: () {
                            if (widget.onSwitchTab != null) {
                              widget.onSwitchTab!(3);
                              return;
                            }
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => OnlineEditorsScreen(
                                  categoryName: 'Insta Reels',
                                  onSelectEditor: (ed) {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute(
                                        builder: (_) => RapidStudioScreen(
                                          categoryName: 'Insta Reels',
                                          basePrice: 79,
                                          initialEditor: ed,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            );
                          },
                        ),
                        const Divider(height: 1),
                        _menuTile(
                          icon: Icons.local_offer_rounded,
                          iconColor: const Color(0xFF7C3AED),
                          title: 'Active Promo Offers',
                          subtitle: '${_promos.length} instant discount codes available',
                          badgeText: _promos.isNotEmpty ? '${_promos.length} Offers' : null,
                          badgeColor: const Color(0xFF7C3AED),
                          onTap: _openPromoOffersSheet,
                        ),
                        const Divider(height: 1),
                        _menuTile(
                          icon: Icons.support_agent_rounded,
                          iconColor: const Color(0xFFE11D48),
                          title: 'Creator Protection & FAQ',
                          subtitle: '3-min reassign guarantee & live sync guide',
                          onTap: _openHelpSheet,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 5. DEDICATED SIGN OUT PILL
                  OutlinedButton.icon(
                    onPressed: _logout,
                    icon: const Icon(Icons.logout_rounded, size: 18),
                    label: Text('Sign Out ($_email)', overflow: TextOverflow.ellipsis),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFFDC2626),
                      backgroundColor: const Color(0xFFFEF2F2),
                      side: const BorderSide(color: Color(0xFFFECACA)),
                      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Future<void> _openAddMoneyDialog() async {
    final amountCtrl = TextEditingController(text: '500');
    String method = 'UPI Instant';
    bool submitting = false;

    await showDialog(
      context: context,
      builder: (dlgCtx) => StatefulBuilder(
        builder: (_, setDlgState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF0F172A)),
              SizedBox(width: 8),
              Text('Add Money to Wallet', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Current Balance: ₹${_walletBalance.toInt()}',
                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [100, 250, 500, 1000].map((amt) {
                  return ActionChip(
                    label: Text('+₹$amt', style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFBE123C))),
                    backgroundColor: const Color(0xFFFFF1F2),
                    side: const BorderSide(color: Color(0xFFFECDD3)),
                    onPressed: () => setDlgState(() => amountCtrl.text = '$amt'),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Amount (₹)',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: method,
                decoration: const InputDecoration(labelText: 'Payment Method', border: OutlineInputBorder()),
                items: const [
                  DropdownMenuItem(value: 'UPI Instant', child: Text('UPI Instant (GPay / PhonePe)')),
                  DropdownMenuItem(value: 'Debit / Credit Card', child: Text('Debit / Credit Card')),
                  DropdownMenuItem(value: 'NetBanking', child: Text('NetBanking')),
                ],
                onChanged: (v) {
                  if (v != null) setDlgState(() => method = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: submitting ? null : () => Navigator.pop(dlgCtx),
              child: const Text('Cancel'),
            ),
            ElevatedButton.icon(
              onPressed: submitting
                  ? null
                  : () async {
                      final amt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
                      if (amt <= 0) return;
                      setDlgState(() => submitting = true);
                      try {
                        final res = await AuthHttp.post(
                          Uri.parse('${ApiConfig.baseUrl}/api/wallet/topup'),
                          headers: {'Content-Type': 'application/json'},
                          body: jsonEncode({
                            'email': _email,
                            'amount': amt,
                            'method': method,
                          }),
                        );
                        if (res.statusCode == 200) {
                          if (dlgCtx.mounted) Navigator.pop(dlgCtx);
                          await _loadRealProfile();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                backgroundColor: const Color(0xFF16A34A),
                                content: Text('Added ₹${amt.toInt()} to your EditGo Wallet!'),
                              ),
                            );
                          }
                        } else {
                          setDlgState(() => submitting = false);
                        }
                      } catch (_) {
                        setDlgState(() => submitting = false);
                      }
                    },
              icon: const Icon(Icons.add_circle_outline_rounded, size: 17),
              label: Text(submitting ? 'Adding...' : 'Add Money'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openWalletHistorySheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          maxChildSize: 0.85,
          builder: (_, scrollCtrl) => Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('EditGo Wallet Ledger', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF0F172A))),
                const SizedBox(height: 4),
                Text(
                  'Available: ₹${_walletBalance.toInt()} • In Escrow: ₹${_escrowHeldTotal.toInt()}',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _walletTransactions.isEmpty
                      ? const Center(child: Text('No wallet transactions yet. Add money to get started!', style: TextStyle(color: Color(0xFF64748B))))
                      : ListView.separated(
                          controller: scrollCtrl,
                          itemCount: _walletTransactions.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final t = _walletTransactions[idx];
                            final type = (t['type'] ?? '').toString();
                            final amt = (t['amount'] is num) ? (t['amount'] as num).toDouble() : 0.0;
                            final isCredit = amt >= 0;
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(vertical: 4),
                              leading: Container(
                                padding: const EdgeInsets.all(9),
                                decoration: BoxDecoration(
                                  color: isCredit ? const Color(0xFFDCFCE7) : const Color(0xFFFFE4E6),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(
                                  isCredit ? Icons.arrow_downward_rounded : Icons.lock_clock_rounded,
                                  size: 18,
                                  color: isCredit ? const Color(0xFF15803D) : const Color(0xFFBE123C),
                                ),
                              ),
                              title: Text(
                                (t['description'] ?? type).toString(),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: Color(0xFF0F172A)),
                              ),
                              subtitle: Text(
                                type,
                                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                              ),
                              trailing: Text(
                                '${isCredit ? '+' : '-'}₹${amt.abs().toInt()}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w900,
                                  fontSize: 14,
                                  color: isCredit ? const Color(0xFF15803D) : const Color(0xFFBE123C),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditGoWalletCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF0F766E), Color(0xFF115E59)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F766E).withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('EDITGO ESCROW WALLET', style: TextStyle(color: Color(0xFFCCFBF1), fontSize: 10.5, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
                    Text('Protected checkout balance', style: TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: _openWalletHistorySheet,
                icon: const Icon(Icons.receipt_long_rounded, size: 15, color: Colors.white),
                label: const Text('History', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('₹${_walletBalance.toInt()}', style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900)),
                  Text(
                    _escrowHeldTotal > 0 ? '₹${_escrowHeldTotal.toInt()} currently held in Escrow' : 'Ready for instant studio orders',
                    style: const TextStyle(color: Color(0xFF99F6E4), fontSize: 11.5, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              ElevatedButton.icon(
                onPressed: _openAddMoneyDialog,
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('Add Money', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12.5)),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFF115E59),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _menuTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? badgeText,
    Color badgeColor = const Color(0xFF0F172A),
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: iconColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Row(
        children: [
          Flexible(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.8, color: Color(0xFF0F172A)))),
          if (badgeText != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: badgeColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Text(badgeText, style: TextStyle(color: badgeColor, fontSize: 10, fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.8, color: Color(0xFF64748B))),
      trailing: const Icon(Icons.chevron_right_rounded, color: Color(0xFF94A3B8)),
      onTap: onTap,
    );
  }

  Widget _statCard({
    required String label,
    required String value,
    required IconData icon,
    required Color accent,
    required Color bgTint,
    required Color borderTint,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bgTint,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderTint, width: 1.2),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(color: accent.withValues(alpha: 0.14), blurRadius: 8, offset: const Offset(0, 3)),
              ],
            ),
            child: Icon(icon, size: 19, color: accent),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: Color(0xFF64748B), fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: accent)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
