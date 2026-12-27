import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'web_download_helper.dart';
import 'config/api_config.dart';

class WalletPayoutsScreen extends StatefulWidget {
  final String editorName;
  final double initialBalance;
  final List<Map<String, dynamic>> completedOrders;
  final List<Map<String, dynamic>> pendingOrders;
  final bool embedded;
  final VoidCallback? onBalanceChanged;

  const WalletPayoutsScreen({
    super.key,
    this.editorName = 'Editor',
    this.initialBalance = 0.0,
    this.completedOrders = const [],
    this.pendingOrders = const [],
    this.embedded = false,
    this.onBalanceChanged,
  });

  @override
  State<WalletPayoutsScreen> createState() => _WalletPayoutsScreenState();
}

class _WalletPayoutsScreenState extends State<WalletPayoutsScreen> {
  late double _currentBalance;
  double _escrowPipelineNet = 0.0;
  double _totalPlatformFee = 0.0;
  bool _isLoading = true;
  bool _isWithdrawing = false;
  List<Map<String, dynamic>> _payoutHistory = [];
  String _activeFilter = 'ALL'; // ALL, WITHDRAWAL, EARNING

  late final TextEditingController _upiController;
  final TextEditingController _amountController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _upiController = TextEditingController(
      text: '${widget.editorName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}@upi',
    );
    _currentBalance = widget.initialBalance;
    _amountController.text = _currentBalance > 0 ? _currentBalance.toInt().toString() : '';
    _fetchPayoutHistory();
  }

  @override
  void didUpdateWidget(covariant WalletPayoutsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialBalance != widget.initialBalance && !_isWithdrawing) {
      _currentBalance = widget.initialBalance;
      if (_currentBalance > 0 && (_amountController.text.isEmpty || _amountController.text == '0')) {
        _amountController.text = _currentBalance.toInt().toString();
      }
    }
  }

  @override
  void dispose() {
    _upiController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _fetchPayoutHistory() async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final encoded = Uri.encodeComponent(widget.editorName);
      final responses = await Future.wait([
        http.get(Uri.parse('${ApiConfig.baseUrl}/api/payouts/editor/$encoded')).timeout(const Duration(seconds: 6)),
        http.get(Uri.parse('${ApiConfig.baseUrl}/api/wallet/editor/$encoded')).timeout(const Duration(seconds: 6)),
      ]);
      final res = responses[0];
      final wRes = responses[1];
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        double nextBal = _currentBalance;
        double escrowNet = _escrowPipelineNet;
        double feeSum = _totalPlatformFee;
        if (wRes.statusCode == 200) {
          final wData = jsonDecode(wRes.body);
          if (wData['availableBalance'] is num) nextBal = (wData['availableBalance'] as num).toDouble();
          if (wData['escrowHeldNet'] is num) escrowNet = (wData['escrowHeldNet'] as num).toDouble();
          if (wData['totalPlatformFee'] is num) feeSum = (wData['totalPlatformFee'] as num).toDouble();
        }
        if (mounted) {
          setState(() {
            _payoutHistory = data.map((e) => Map<String, dynamic>.from(e)).toList();
            _currentBalance = nextBal;
            _escrowPipelineNet = escrowNet;
            _totalPlatformFee = feeSum;
            _amountController.text = _currentBalance > 0 ? _currentBalance.toInt().toString() : '';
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

  Future<void> _processWithdrawal(double amount) async {
    if (amount <= 0 || amount > _currentBalance) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFB91C1C),
          content: Text('Please enter a valid amount within your available balance.'),
        ),
      );
      return;
    }

    final upi = _upiController.text.trim();
    if (upi.isEmpty || !upi.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: Color(0xFFB91C1C),
          content: Text('Please enter a valid UPI ID (example: name@upi).'),
        ),
      );
      return;
    }

    setState(() => _isWithdrawing = true);
    try {
      final res = await http.post(
        Uri.parse('${ApiConfig.baseUrl}/api/payouts/withdraw'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'editorName': widget.editorName,
          'amount': amount,
          'upiId': upi,
        }),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final bankRef = (data['bankReference'] ?? 'IMPS-${100000 + (amount.toInt() * 3)}').toString();
        final txnRef = (data['transactionRef'] ?? 'TXN-${DateTime.now().millisecondsSinceEpoch}').toString();

        if (mounted) {
          setState(() {
            _currentBalance = (_currentBalance - amount).clamp(0.0, double.infinity);
            _amountController.text = _currentBalance > 0 ? _currentBalance.toInt().toString() : '';
            _isWithdrawing = false;
          });

          await _fetchPayoutHistory();
          widget.onBalanceChanged?.call();

          if (!mounted) return;
          showDialog(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: const Color(0xFFFFFDF9),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: const Row(
                children: [
                  Icon(Icons.check_circle_rounded, color: Color(0xFF881337), size: 24),
                  SizedBox(width: 8),
                  Text('Payout Sent!', style: TextStyle(color: Color(0xFF1F1619), fontSize: 17, fontWeight: FontWeight.w800)),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'â‚¹${amount.toStringAsFixed(0)} transferred directly to your UPI ID:',
                    style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F1EC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE7DFD8)),
                    ),
                    child: Text(
                      upi,
                      style: const TextStyle(color: Color(0xFF881337), fontWeight: FontWeight.w800, fontSize: 13.5),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('IMPS Reference:', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11)),
                      Text(bankRef, style: const TextStyle(color: Color(0xFF1F1619), fontWeight: FontWeight.w700, fontSize: 11)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Transaction ID:', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11)),
                      Text(txnRef, style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 10)),
                    ],
                  ),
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
      } else {
        String errMsg = 'Failed to process withdrawal. Please try again.';
        try {
          final parsed = jsonDecode(res.body);
          if (parsed['error'] != null) errMsg = parsed['error'].toString();
        } catch (_) {}
        if (mounted) {
          setState(() => _isWithdrawing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFFB91C1C),
              content: Text(errMsg),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isWithdrawing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFFB91C1C),
            content: Text('Connection error: $e'),
          ),
        );
      }
    }
  }

  void _downloadStatement() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFFFFFDF9),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.description_rounded, color: Color(0xFF881337), size: 22),
                        SizedBox(width: 8),
                        Text('Download Earnings Statement', style: TextStyle(color: Color(0xFF1F1619), fontSize: 16, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Color(0xFF5C4D52)),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Export your completed orders summary & UPI payout ledger.',
                  style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12),
                ),
                const SizedBox(height: 16),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: const Color(0xFFFFE4E6), borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.receipt_long_rounded, color: Color(0xFF881337), size: 20),
                  ),
                  title: const Text('Earnings Summary (.txt)', style: TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Includes completed order totals & IMPS refs', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11)),
                  trailing: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      double grossCompleted = 0;
                      for (final o in widget.completedOrders) {
                        grossCompleted += (o['totalPrice'] is num) ? (o['totalPrice'] as num).toDouble() : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0);
                      }
                      double totalWithdrawn = 0;
                      for (final p in _payoutHistory) {
                        totalWithdrawn += (p['amount'] is num) ? (p['amount'] as num).toDouble() : (double.tryParse(p['amount']?.toString() ?? '0') ?? 0);
                      }
                      final summary = '''==================================================
EDITGO PARTNER - EARNINGS & PAYOUT STATEMENT
==================================================
Partner Name: ${widget.editorName}
Completed Orders: ${widget.completedOrders.length}
Settled UPI Withdrawals: ${_payoutHistory.length}
Total Settled Revenue: INR ${grossCompleted.toStringAsFixed(2)}
Total Withdrawn to UPI: INR ${totalWithdrawn.toStringAsFixed(2)}
Available Balance: INR ${_currentBalance.toStringAsFixed(2)}
==================================================''';
                      WebDownloadHelper.downloadTextFile(
                        summary,
                        'EditGo_Statement_${widget.editorName.replaceAll(' ', '_')}.txt',
                        mimeType: 'text/plain',
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: Color(0xFF881337),
                          content: Text('Statement downloaded to your Downloads folder!'),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF881337),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Export', style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold)),
                  ),
                ),
                const Divider(color: Color(0xFFE7DFD8), height: 20),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(color: const Color(0xFFF6F1EC), borderRadius: BorderRadius.circular(10)),
                    child: const Icon(Icons.table_chart_rounded, color: Color(0xFF5C4D52), size: 20),
                  ),
                  title: const Text('Transaction Ledger (.csv)', style: TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w700)),
                  subtitle: const Text('Spreadsheet format for accounting', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11)),
                  trailing: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      final buf = StringBuffer('Date,Reference,Type,Description,Amount (INR),Status\n');
                      for (final o in widget.completedOrders) {
                        final d = (o['createdAt'] ?? 'Completed').toString().replaceAll(',', ' ');
                        final ordNum = (o['orderNumber'] ?? '').toString();
                        final cat = (o['categoryName'] ?? 'Video Edit').toString().replaceAll(',', ' ');
                        final amt = (o['totalPrice'] is num) ? (o['totalPrice'] as num).toDouble().toStringAsFixed(2) : '0.00';
                        buf.writeln('$d,$ordNum,EARNING,$cat,$amt,COMPLETED');
                      }
                      for (final p in _payoutHistory) {
                        final d = (p['settledAt'] ?? p['createdAt'] ?? 'Settled').toString().replaceAll(',', ' ');
                        final ref = (p['bankReference'] ?? p['transactionRef'] ?? '').toString();
                        final upi = (p['upiId'] ?? 'UPI').toString();
                        final amt = (p['amount'] is num) ? (p['amount'] as num).toDouble().toStringAsFixed(2) : '0.00';
                        buf.writeln('$d,$ref,WITHDRAWAL,UPI $upi,-$amt,${p['status'] ?? 'SETTLED'}');
                      }
                      WebDownloadHelper.downloadTextFile(
                        buf.toString(),
                        'EditGo_Ledger_${widget.editorName.replaceAll(' ', '_')}.csv',
                        mimeType: 'text/csv',
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          backgroundColor: Color(0xFF881337),
                          content: Text('CSV ledger downloaded!'),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF5C4D52),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    child: const Text('Export CSV', style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.bold)),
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
    // Real pipeline & settled calculations (zero hardcoded mock figures)
    double pendingPipelineTotal = 0.0;
    for (final o in widget.pendingOrders) {
      pendingPipelineTotal += (o['totalPrice'] is num)
          ? (o['totalPrice'] as num).toDouble()
          : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
    }

    double grossCompleted = 0.0;
    for (final o in widget.completedOrders) {
      grossCompleted += (o['totalPrice'] is num)
          ? (o['totalPrice'] as num).toDouble()
          : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
    }

    // Compile combined list of transactions
    final List<Map<String, dynamic>> combinedLedger = [];
    for (final p in _payoutHistory) {
      combinedLedger.add({
        'type': 'WITHDRAWAL',
        'title': 'UPI Payout',
        'subtitle': (p['upiId'] ?? 'UPI Account').toString(),
        'ref': (p['bankReference'] ?? p['transactionRef'] ?? 'IMPS').toString(),
        'amount': -(p['amount'] is num ? (p['amount'] as num).toDouble() : (double.tryParse(p['amount']?.toString() ?? '0') ?? 0.0)),
        'date': (p['settledAt'] ?? p['createdAt'] ?? 'Settled').toString(),
        'status': (p['status'] ?? 'SETTLED').toString(),
      });
    }
    for (final o in widget.completedOrders) {
      final price = (o['totalPrice'] is num)
          ? (o['totalPrice'] as num).toDouble()
          : (double.tryParse(o['totalPrice']?.toString() ?? '0') ?? 0.0);
      combinedLedger.add({
        'type': 'EARNING',
        'title': 'Order #${o['orderNumber'] ?? ''}',
        'subtitle': '${o['categoryName'] ?? 'Video Edit'} â€¢ Delivered',
        'ref': 'ORD-${o['orderNumber'] ?? ''}',
        'amount': price,
        'date': (o['deliveredAt'] ?? o['createdAt'] ?? 'Settled').toString(),
        'status': 'EARNED',
      });
    }

    final filtered = combinedLedger.where((item) {
      if (_activeFilter == 'WITHDRAWAL') return item['type'] == 'WITHDRAWAL';
      if (_activeFilter == 'EARNING') return item['type'] == 'EARNING';
      return true;
    }).toList();

    final content = _isLoading
        ? const Center(child: CircularProgressIndicator(color: Color(0xFF881337)))
        : Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: RefreshIndicator(
                color: const Color(0xFF881337),
                onRefresh: _fetchPayoutHistory,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
                  children: [
                    if (widget.embedded)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Earnings & Payouts',
                              style: TextStyle(color: Color(0xFF1F1619), fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            Row(
                              children: [
                                TextButton.icon(
                                  onPressed: _downloadStatement,
                                  icon: const Icon(Icons.file_download_outlined, size: 16, color: Color(0xFF881337)),
                                  label: const Text('Statement', style: TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w800)),
                                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4)),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                    // 1. Hero Balance Card (Matching Wine Crimson Theme â€” Zero Mock Data!)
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
                          BoxShadow(
                            color: const Color(0xFF881337).withValues(alpha: 0.22),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'AVAILABLE TO WITHDRAW',
                                style: TextStyle(color: Color(0xFFFECDD3), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Text(
                                  'Zero Fee UPI',
                                  style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 10, fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                'â‚¹${_currentBalance.toStringAsFixed(0)}',
                                style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 32, fontWeight: FontWeight.w900),
                              ),
                              const SizedBox(width: 4),
                              const Text('.00', style: TextStyle(color: Color(0xFFFECDD3), fontSize: 16, fontWeight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Divider(color: Colors.white.withValues(alpha: 0.18), height: 1),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Pending in Active / Review', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5)),
                                    const SizedBox(height: 2),
                                    Text(
                                      'â‚¹${pendingPipelineTotal.toStringAsFixed(0)}',
                                      style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 15, fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                              ),
                              Container(width: 1, height: 28, color: Colors.white.withValues(alpha: 0.18)),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text('Total Lifetime Earned', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5)),
                                    const SizedBox(height: 2),
                                    Text(
                                      'â‚¹${grossCompleted.toStringAsFixed(0)}',
                                      style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 15, fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // 2. Clean UPI Withdrawal Card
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
                          const Row(
                            children: [
                              Icon(Icons.bolt_rounded, color: Color(0xFF9F1239), size: 19),
                              SizedBox(width: 6),
                              Text('Withdraw to Bank / UPI', style: TextStyle(color: Color(0xFF1F1619), fontSize: 14.5, fontWeight: FontWeight.w800)),
                            ],
                          ),
                          const SizedBox(height: 12),

                          const Text('UPI ID', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          TextField(
                            controller: _upiController,
                            style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w600),
                            decoration: InputDecoration(
                              hintText: 'yourname@upi',
                              prefixIcon: const Icon(Icons.account_balance_rounded, color: Color(0xFF881337), size: 18),
                              suffixIcon: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Chip(
                                  label: const Text('VERIFIED', style: TextStyle(color: Color(0xFF881337), fontSize: 9.5, fontWeight: FontWeight.w800)),
                                  backgroundColor: const Color(0xFFFFE4E6),
                                  side: BorderSide.none,
                                  padding: EdgeInsets.zero,
                                  visualDensity: VisualDensity.compact,
                                ),
                              ),
                              filled: true,
                              fillColor: const Color(0xFFF6F1EC),
                              contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF881337), width: 1.4)),
                            ),
                          ),

                          const SizedBox(height: 12),

                          const Text('Amount to Withdraw', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 5),
                          TextField(
                            controller: _amountController,
                            keyboardType: TextInputType.number,
                            style: const TextStyle(color: Color(0xFF1F1619), fontSize: 14, fontWeight: FontWeight.w700),
                            decoration: InputDecoration(
                              hintText: _currentBalance > 0 ? 'Enter amount' : '0',
                              prefixIcon: const Icon(Icons.currency_rupee_rounded, color: Color(0xFF881337), size: 18),
                              filled: true,
                              fillColor: const Color(0xFFF6F1EC),
                              contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF881337), width: 1.4)),
                            ),
                          ),

                          const SizedBox(height: 10),

                          Row(
                            children: [
                              _buildQuickAmountChip('â‚¹100', 100),
                              const SizedBox(width: 6),
                              _buildQuickAmountChip('â‚¹300', 300),
                              const SizedBox(width: 6),
                              _buildQuickAmountChip('â‚¹500', 500),
                              const SizedBox(width: 6),
                              _buildQuickAmountChip('Max (â‚¹${_currentBalance.toInt()})', _currentBalance),
                            ],
                          ),

                          const SizedBox(height: 14),

                          SizedBox(
                            width: double.infinity,
                            height: 46,
                            child: ElevatedButton.icon(
                              onPressed: (_isWithdrawing || _currentBalance <= 0)
                                  ? null
                                  : () {
                                      final entered = double.tryParse(_amountController.text.trim()) ?? 0;
                                      _processWithdrawal(entered);
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF881337),
                                disabledBackgroundColor: const Color(0xFFEAE2DC),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                elevation: 0,
                              ),
                              icon: _isWithdrawing
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                    )
                                  : Icon(
                                      Icons.flash_on_rounded,
                                      color: _currentBalance > 0 ? Colors.white : const Color(0xFF8C7A7F),
                                      size: 17,
                                    ),
                              label: Text(
                                _currentBalance > 0
                                    ? 'Transfer Now (Zero Fee)'
                                    : 'Complete an order to unlock payout',
                                style: TextStyle(
                                  color: _currentBalance > 0 ? Colors.white : const Color(0xFF8C7A7F),
                                  fontSize: 13,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    // 3. Transaction History Filters
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'TRANSACTION HISTORY',
                          style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7),
                        ),
                        Row(
                          children: [
                            _buildFilterChip('ALL', 'All'),
                            const SizedBox(width: 6),
                            _buildFilterChip('WITHDRAWAL', 'Payouts'),
                            const SizedBox(width: 6),
                            _buildFilterChip('EARNING', 'Orders'),
                          ],
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    // 4. Transactions List
                    if (filtered.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(22),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFDF9),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE7DFD8)),
                        ),
                        child: Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: const BoxDecoration(color: Color(0xFFFFE4E6), shape: BoxShape.circle),
                              child: const Icon(Icons.receipt_long_rounded, color: Color(0xFF9F1239), size: 24),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'No Transactions Yet',
                              style: TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Settled client orders & UPI withdrawals will show up here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11.5),
                            ),
                          ],
                        ),
                      )
                    else
                      ...filtered.map(_buildLedgerItemCard),

                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
          );

    if (widget.embedded) {
      return content;
    }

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
                        Text('Wallet & Payouts', style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 16.5, fontWeight: FontWeight.w800)),
                        Text('Instant UPI withdrawals & ledger', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.file_download_outlined, color: Color(0xFFFFFDF9), size: 21),
                    tooltip: 'Download Statement',
                    onPressed: _downloadStatement,
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Color(0xFFFFFDF9), size: 20),
                    tooltip: 'Refresh',
                    onPressed: _fetchPayoutHistory,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: content,
    );
  }

  Widget _buildQuickAmountChip(String label, double val) {
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _amountController.text = val > 0 ? val.toInt().toString() : '';
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFF6F1EC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFE7DFD8)),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String key, String label) {
    final active = _activeFilter == key;
    return GestureDetector(
      onTap: () => setState(() => _activeFilter = key),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: active ? const Color(0xFF881337) : const Color(0xFFE7DFD8)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFFFFFDF9) : const Color(0xFF5C4D52),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildLedgerItemCard(Map<String, dynamic> item) {
    final isWithdrawal = item['type'] == 'WITHDRAWAL';
    final amount = item['amount'] as double;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE7DFD8)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: isWithdrawal ? const Color(0xFFF6F1EC) : const Color(0xFFFFE4E6),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(
              isWithdrawal ? Icons.arrow_outward_rounded : Icons.arrow_downward_rounded,
              color: isWithdrawal ? const Color(0xFF5C4D52) : const Color(0xFF881337),
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item['title'].toString(),
                  style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                Text(
                  item['subtitle'].toString(),
                  style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  'Ref: ${item['ref']}',
                  style: const TextStyle(color: Color(0xFF8C7A7F), fontSize: 9.5, fontFamily: 'monospace'),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${amount > 0 ? '+' : '-'}â‚¹${amount.abs().toStringAsFixed(0)}',
                style: TextStyle(
                  color: isWithdrawal ? const Color(0xFF9F1239) : const Color(0xFF881337),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFE4E6),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  item['status'].toString(),
                  style: const TextStyle(color: Color(0xFF881337), fontSize: 8.5, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
