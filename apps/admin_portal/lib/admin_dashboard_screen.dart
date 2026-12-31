import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'admin_auth_screen.dart';
import 'session/admin_session.dart';
import 'upload/image_upload_helper.dart';
import 'player/video_player_widget.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

class AdminDashboardScreen extends StatefulWidget {
  final String token;
  final String adminName;
  final String adminEmail;

  const AdminDashboardScreen({
    super.key,
    required this.token,
    required this.adminName,
    required this.adminEmail,
  });

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  int _selectedIndex = 0;
  final TabHistoryController _tabHistory = TabHistoryController(homeTab: 0);

  void _switchTab(int index) {
    if (!mounted) return;
    setState(() {
      _tabHistory.pushTab(index);
      _selectedIndex = index;
    });
  }

  void _handleAdminBack() {
    AppNavigation.handleRootBack(
      context,
      appTitle: 'EditGo Admin',
      tryPopNested: () {
        if (_tabHistory.canPop) {
          setState(() => _selectedIndex = _tabHistory.pop());
          return true;
        }
        return false;
      },
    );
  }
  bool _isLoading = true;
  String? _error;
  late String _adminName;

  Map<String, dynamic> _overview = {};
  List<Map<String, dynamic>> _orders = [];
  List<Map<String, dynamic>> _editors = [];
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _payouts = [];
  List<Map<String, dynamic>> _promos = [];
  List<Map<String, dynamic>> _services = [];

  String _orderFilter = 'ALL';
  String _editorKycFilter = 'ALL';
  String _orderSearch = '';
  final TextEditingController _orderSearchCtrl = TextEditingController();
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _adminName = widget.adminName;
    _fetchAll();
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted) _fetchAll(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _orderSearchCtrl.dispose();
    super.dispose();
  }

  Map<String, String> get _authHeaders => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${widget.token}',
      };

  Future<void> _fetchAll({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final responses = await Future.wait([
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/admin/overview'), headers: _authHeaders).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders')).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/admin/editors'), headers: _authHeaders).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/admin/users'), headers: _authHeaders).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/admin/payouts'), headers: _authHeaders).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/admin/promos'), headers: _authHeaders).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/admin/services'), headers: _authHeaders).timeout(const Duration(seconds: 30)),
      ]);

      if (responses[0].statusCode == 401 || responses[0].statusCode == 403) {
        await _signOut();
        return;
      }

      if (mounted) {
        setState(() {
          if (responses[0].statusCode == 200) {
            _overview = Map<String, dynamic>.from(jsonDecode(responses[0].body));
          }
          if (responses[1].statusCode == 200) {
            _orders = (jsonDecode(responses[1].body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
          }
          if (responses[2].statusCode == 200) {
            _editors = (jsonDecode(responses[2].body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
          }
          if (responses[3].statusCode == 200) {
            _users = (jsonDecode(responses[3].body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
          }
          if (responses[4].statusCode == 200) {
            _payouts = (jsonDecode(responses[4].body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
          }
          if (responses[5].statusCode == 200) {
            _promos = (jsonDecode(responses[5].body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
          }
          if (responses.length > 6 && responses[6].statusCode == 200) {
            _services = (jsonDecode(responses[6].body) as List).map((e) => Map<String, dynamic>.from(e)).toList();
          }
          _isLoading = false;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted && !silent) {
        setState(() {
          _isLoading = false;
          _error = 'Cannot connect to backend (${ApiConfig.baseUrl}).';
        });
      }
    }
  }

  Future<void> _signOut() async {
    await AdminSessionStorage.clearAll();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AdminAuthScreen()),
      (_) => false,
    );
  }

  Future<void> _reassignOrder(String orderNumber, String editorName) async {
    try {
      final res = await AuthHttp.patch(
        Uri.parse('${ApiConfig.baseUrl}/api/admin/orders/$orderNumber/assign'),
        headers: _authHeaders,
        body: jsonEncode({'editorName': editorName}),
      );
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFF15803D), content: Text('Order #$orderNumber assigned to $editorName')),
        );
        _fetchAll(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _updateOrderStatus(String orderNumber, String newStatus) async {
    try {
      final res = await AuthHttp.patch(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNumber/status?status=$newStatus'),
        headers: _authHeaders,
      );
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFF1B4D3E), content: Text('Order #$orderNumber updated to ${_statusMeta(newStatus).label}')),
        );
        _fetchAll(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _resolveDispute(String orderNumber, String decision, String note) async {
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/admin/orders/$orderNumber/resolve-dispute'),
        headers: _authHeaders,
        body: jsonEncode({'decision': decision, 'note': note}),
      );
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: decision == 'REFUND_CLIENT' ? const Color(0xFF0F766E) : const Color(0xFF15803D),
            content: Text(decision == 'REFUND_CLIENT'
                ? 'Escrow refunded to client wallet for #$orderNumber!'
                : 'Escrow released to editor for #$orderNumber!'),
          ),
        );
        _fetchAll(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _toggleEditorDuty(String editorName, bool nextOnline) async {
    try {
      final res = await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(editorName)}/duty'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'isOnDuty': nextOnline}),
      );
      if (res.statusCode == 200 && mounted) {
        _fetchAll(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _editEditorDialog(Map<String, dynamic> editor) async {
    final name = (editor['name'] ?? '').toString();
    final badgeCtrl = TextEditingController(text: (editor['badge'] ?? 'PRO').toString());
    final speedCtrl = TextEditingController(text: (editor['speed'] ?? '20 mins delivery').toString());

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Manage Editor: $name', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: badgeCtrl, decoration: const InputDecoration(labelText: 'Badge (e.g. TOP RATED PRO)')),
            const SizedBox(height: 10),
            TextField(controller: speedCtrl, decoration: const InputDecoration(labelText: 'Delivery Speed')),
            const SizedBox(height: 10),
            const Text(
              'Note: Order pricing is controlled centrally by Admin Category Rules.',
              style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B4D3E), foregroundColor: Colors.white),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != true) return;
    try {
      await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(name)}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'badge': badgeCtrl.text.trim(),
          'speed': speedCtrl.text.trim(),
        }),
      );
      _fetchAll(silent: true);
    } catch (_) {}
  }

  Future<void> _openCategoryEditorDialog({Map<String, dynamic>? svc}) async {
    final isEdit = svc != null;
    final id = isEdit ? (svc['id'] as num).toInt() : 0;
    final initTitle = isEdit ? (svc['title'] ?? '').toString() : '';
    final initMin = isEdit ? (svc['minPrice'] ?? svc['basePrice'] ?? 49) as num : 49;
    final initMax = isEdit ? (svc['maxPrice'] ?? 149) as num : 149;
    final initMaxSec = isEdit ? (svc['maxDurationSeconds'] ?? 180) as num : 180;
    final initEta = isEdit ? (svc['etaMinutes'] ?? 20) as num : 20;
    String bgHex = isEdit ? (svc['bgColorHex'] ?? '0xFFF9C80E').toString() : '0xFFF9C80E';
    String fgHex = isEdit ? (svc['fgColorHex'] ?? '0xFF5D1049').toString() : '0xFF5D1049';
    String imageUrl = isEdit ? (svc['imageUrl'] ?? '').toString().trim() : '';
    bool active = isEdit ? (svc['isActive'] == true) : true;
    bool uploading = false;

    final titleCtrl = TextEditingController(text: initTitle);
    final minCtrl = TextEditingController(text: initMin.toInt().toString());
    final maxCtrl = TextEditingController(text: initMax.toInt().toString());
    final maxMinsCtrl = TextEditingController(text: ((initMaxSec / 60).clamp(1, 120)).round().toString());
    final etaCtrl = TextEditingController(text: initEta.toInt().toString());

    const colorPresets = [
      (label: 'Gold', bg: '0xFFF9C80E', fg: '0xFF5D1049'),
      (label: 'Peach', bg: '0xFFFCE2BE', fg: '0xFF00897B'),
      (label: 'Teal', bg: '0xFF00ACA6', fg: '0xFFFFFFFF'),
      (label: 'Pink', bg: '0xFFF4B4CE', fg: '0xFFFFFFFF'),
      (label: 'Sky', bg: '0xFF2CB5E8', fg: '0xFFFFFFFF'),
      (label: 'Amber', bg: '0xFFF39C12', fg: '0xFFFFFFFF'),
      (label: 'Purple', bg: '0xFF6326DC', fg: '0xFFFFFFFF'),
      (label: 'Coral', bg: '0xFFF43F5E', fg: '0xFFFFFFFF'),
      (label: 'Mint', bg: '0xFF0CAF72', fg: '0xFFFFFFFF'),
      (label: 'Cobalt', bg: '0xFF2563EB', fg: '0xFFFFFFFF'),
    ];

    Color parseHex(String hex, Color fb) {
      final clean = hex.replaceFirst('0x', '').replaceFirst('#', '');
      final v = int.tryParse(clean, radix: 16);
      return v != null ? Color(v) : fb;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setDlgState) {
          final pMin = int.tryParse(minCtrl.text.trim()) ?? initMin.toInt();
          final pMax = int.tryParse(maxCtrl.text.trim()) ?? initMax.toInt();
          final maxM = max(1, int.tryParse(maxMinsCtrl.text.trim()) ?? 3);
          final previewBg = parseHex(bgHex, const Color(0xFFF9C80E));
          final previewFg = parseHex(fgHex, Colors.white);
          final fullImgUrl = imageUrl.isNotEmpty
              ? (imageUrl.startsWith('http') ? imageUrl : '${ApiConfig.baseUrl}$imageUrl')
              : '';

          return AlertDialog(
            title: Text(isEdit ? 'Edit Category: $initTitle' : 'Add New Category', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(labelText: 'Category Name (e.g. Insta Reels, Flyers)'),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: minCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDlgState(() {}),
                            decoration: const InputDecoration(labelText: 'Start Price (₹ Min)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: maxCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDlgState(() {}),
                            decoration: const InputDecoration(labelText: 'End Price (₹ Max)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: maxMinsCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setDlgState(() {}),
                            decoration: const InputDecoration(labelText: 'Max Duration (Mins)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: etaCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'ETA Delivery (Mins)'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    const Text('Card Background Color', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF374151))),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: colorPresets.map((preset) {
                        final selected = bgHex.toUpperCase() == preset.bg.toUpperCase();
                        return InkWell(
                          onTap: () => setDlgState(() {
                            bgHex = preset.bg;
                            fgHex = preset.fg;
                          }),
                          borderRadius: BorderRadius.circular(20),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: parseHex(preset.bg, Colors.amber),
                              shape: BoxShape.circle,
                              border: Border.all(color: selected ? const Color(0xFF111827) : Colors.black12, width: selected ? 2.5 : 1),
                            ),
                            child: selected ? Icon(Icons.check, size: 16, color: parseHex(preset.fg, Colors.white)) : null,
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 14),
                    const Text('Category Image (Shows on User App & View All)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF374151))),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          width: 72,
                          height: 84,
                          decoration: BoxDecoration(
                            color: previewBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFE5E7EB)),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(13),
                            child: fullImgUrl.isNotEmpty
                                ? Image.network(
                                    fullImgUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Center(child: Icon(Icons.broken_image_rounded, color: previewFg)),
                                  )
                                : Center(child: Icon(Icons.image_outlined, color: previewFg, size: 28)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ElevatedButton.icon(
                                onPressed: uploading
                                    ? null
                                    : () async {
                                        setDlgState(() => uploading = true);
                                        final uploaded = await ImageUploadHelper.pickAndUploadImage();
                                        if (!ctx.mounted) return;
                                        setDlgState(() {
                                          uploading = false;
                                          if (uploaded != null) {
                                            final imgPath = (uploaded['imageUrl'] ?? '').toString();
                                            final stored = (uploaded['storedName'] ?? '').toString();
                                            imageUrl = imgPath.isNotEmpty ? imgPath : (stored.isNotEmpty ? '/api/media/image/$stored' : imageUrl);
                                          }
                                        });
                                      },
                                icon: uploading
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.cloud_upload_rounded, size: 17),
                                label: Text(uploading ? 'Uploading...' : (fullImgUrl.isEmpty ? 'Upload Image' : 'Replace Image')),
                                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B4D3E), foregroundColor: Colors.white),
                              ),
                              if (fullImgUrl.isNotEmpty)
                                TextButton.icon(
                                  onPressed: () => setDlgState(() => imageUrl = ''),
                                  icon: const Icon(Icons.delete_outline, size: 16, color: Color(0xFFB91C1C)),
                                  label: const Text('Remove Image', style: TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Visible to Users (Active)', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      value: active,
                      activeThumbColor: const Color(0xFF16A34A),
                      onChanged: (v) => setDlgState(() => active = v),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Text(
                        'Preview: ₹$pMin – ₹$pMax • Max ${maxM}m limit',
                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF065F46), fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(
                onPressed: uploading || titleCtrl.text.trim().isEmpty ? null : () => Navigator.pop(ctx, true),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B4D3E), foregroundColor: Colors.white),
                child: Text(isEdit ? 'Save Category' : 'Create Category'),
              ),
            ],
          );
        },
      ),
    );

    if (saved != true || titleCtrl.text.trim().isEmpty) return;
    final minVal = max(1, int.tryParse(minCtrl.text.trim()) ?? initMin.toInt());
    final maxVal = max(minVal, int.tryParse(maxCtrl.text.trim()) ?? initMax.toInt());
    final maxDurSec = max(1, int.tryParse(maxMinsCtrl.text.trim()) ?? 3) * 60;
    final etaVal = max(5, int.tryParse(etaCtrl.text.trim()) ?? initEta.toInt());
    final payload = {
      'title': titleCtrl.text.trim(),
      'minPrice': minVal,
      'maxPrice': maxVal,
      'maxDurationSeconds': maxDurSec,
      'etaMinutes': etaVal,
      'bgColorHex': bgHex,
      'fgColorHex': fgHex,
      'imageUrl': imageUrl,
      'isActive': active,
    };

    try {
      final res = isEdit
          ? await AuthHttp.put(
              Uri.parse('${ApiConfig.baseUrl}/api/admin/services/$id'),
              headers: _authHeaders,
              body: jsonEncode(payload),
            )
          : await AuthHttp.post(
              Uri.parse('${ApiConfig.baseUrl}/api/admin/services'),
              headers: _authHeaders,
              body: jsonEncode(payload),
            );
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF15803D),
            content: Text('${titleCtrl.text.trim()} saved & synced to User App!'),
          ),
        );
        _fetchAll(silent: true);
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFFB91C1C), content: Text('Failed: ${res.body}')),
        );
      }
    } catch (_) {}
  }

  Future<void> _deleteService(Map<String, dynamic> svc) async {
    final id = (svc['id'] as num).toInt();
    final title = (svc['title'] ?? 'Category').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Category?'),
        content: Text('Remove "$title" from User App categories?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFB91C1C), foregroundColor: Colors.white),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final res = await AuthHttp.delete(Uri.parse('${ApiConfig.baseUrl}/api/admin/services/$id'), headers: _authHeaders);
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFF15803D), content: Text('$title removed.')),
        );
        _fetchAll(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _editServicePricingDialog(Map<String, dynamic> svc) async {
    await _openCategoryEditorDialog(svc: svc);
  }

  Future<void> _toggleServiceActive(Map<String, dynamic> svc) async {
    final id = (svc['id'] as num).toInt();
    final nextActive = !(svc['isActive'] == true);
    try {
      await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/admin/services/$id'),
        headers: _authHeaders,
        body: jsonEncode({'isActive': nextActive}),
      );
      _fetchAll(silent: true);
    } catch (_) {}
  }

  Future<void> _createPromoDialog() async {
    final codeCtrl = TextEditingController();
    final discCtrl = TextEditingController(text: '75');
    final minCtrl = TextEditingController(text: '200');

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create Promo Code', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: codeCtrl, decoration: const InputDecoration(labelText: 'Promo Code (e.g. REEL75)')),
            const SizedBox(height: 10),
            TextField(controller: discCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Discount (₹)')),
            const SizedBox(height: 10),
            TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Min Order Amount (₹)')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B4D3E), foregroundColor: Colors.white),
            child: const Text('Create'),
          ),
        ],
      ),
    );

    if (created != true || codeCtrl.text.trim().isEmpty) return;
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/admin/promos'),
        headers: _authHeaders,
        body: jsonEncode({
          'code': codeCtrl.text.trim().toUpperCase(),
          'discountAmount': double.tryParse(discCtrl.text.trim()) ?? 50.0,
          'minOrderAmount': double.tryParse(minCtrl.text.trim()) ?? 150.0,
        }),
      );
      if (res.statusCode == 200 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: const Color(0xFF15803D), content: Text('Promo ${codeCtrl.text.trim().toUpperCase()} created!')),
        );
        _fetchAll(silent: true);
      }
    } catch (_) {}
  }

  Future<void> _togglePromo(int promoId) async {
    try {
      await AuthHttp.patch(
        Uri.parse('${ApiConfig.baseUrl}/api/admin/promos/$promoId/toggle'),
        headers: _authHeaders,
      );
      _fetchAll(silent: true);
    } catch (_) {}
  }

  Future<void> _editAdminNameDialog() async {
    final ctrl = TextEditingController(text: _adminName);
    final updated = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Update Admin Name'),
        content: TextField(controller: ctrl, decoration: const InputDecoration(labelText: 'Admin Display Name')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B4D3E), foregroundColor: Colors.white),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (updated == null || updated.isEmpty) return;
    try {
      final res = await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
        headers: _authHeaders,
        body: jsonEncode({'name': updated}),
      );
      if (res.statusCode == 200) {
        await AdminSessionStorage.write('admin_name', updated);
        if (mounted) setState(() => _adminName = updated);
      }
    } catch (_) {}
  }

  ({String label, Color bg, Color fg, IconData icon}) _statusMeta(String status) {
    switch (status) {
      case 'MATCHING':
      case 'CREATED':
        return (label: 'Finding Editor', bg: const Color(0xFFFEF3C7), fg: const Color(0xFFB45309), icon: Icons.radar_rounded);
      case 'ASSIGNED':
        return (label: 'Assigned • Waiting Accept', bg: const Color(0xFFFFEDD5), fg: const Color(0xFFC2410C), icon: Icons.person_pin_rounded);
      case 'IN_PROGRESS':
        return (label: 'Editing In Progress', bg: const Color(0xFFDBEAFE), fg: const Color(0xFF1D4ED8), icon: Icons.movie_edit);
      case 'DRAFT_SUBMITTED':
      case 'CUSTOMER_REVIEW':
        return (label: 'Draft Ready for Review', bg: const Color(0xFFF3E8FF), fg: const Color(0xFF7E22CE), icon: Icons.rate_review_rounded);
      case 'REVISION_REQUESTED':
        return (label: 'Revision Requested', bg: const Color(0xFFFEE2E2), fg: const Color(0xFFB91C1C), icon: Icons.replay_rounded);
      case 'COMPLETED':
        return (label: 'Completed & Approved', bg: const Color(0xFFDCFCE7), fg: const Color(0xFF15803D), icon: Icons.verified_rounded);
      case 'CANCELLED':
        return (label: 'Cancelled', bg: const Color(0xFFE5E7EB), fg: const Color(0xFF4B5563), icon: Icons.cancel_outlined);
      default:
        return (label: status, bg: const Color(0xFFE5E7EB), fg: const Color(0xFF374151), icon: Icons.info_outline);
    }
  }

  String _formatDate(dynamic raw) {
    if (raw == null) return '—';
    final dt = DateTime.tryParse(raw.toString());
    if (dt == null) return raw.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day}/${dt.month}/${dt.year} • $hh:$mm';
  }

  void _openOrderDetailsDialog(Map<String, dynamic> o) {
    final num = (o['orderNumber'] ?? '').toString();
    final status = (o['status'] ?? 'UNKNOWN').toString();
    final meta = _statusMeta(status);
    final cat = (o['categoryName'] ?? 'Reel').toString();
    final dur = (o['videoDurationSeconds'] ?? 0).toString();
    final eta = (o['estimatedDeliveryMinutes'] ?? 20).toString();
    final price = (o['totalPrice'] ?? 0).toString();
    final editor = (o['assignedEditorName'] ?? 'Unassigned').toString();
    final customerName = (o['customerName'] ?? '').toString().trim();
    final customerEmail = (o['customerEmail'] ?? '').toString().trim();
    final customerDisplay = customerName.isNotEmpty
        ? (customerEmail.isNotEmpty ? '$customerName ($customerEmail)' : customerName)
        : (customerEmail.isNotEmpty ? customerEmail : 'Legacy Demo Order');
    final instructions = (o['instructions'] ?? 'No instructions provided').toString();
    final file = (o['mainVideoFilename'] ?? '—').toString();
    final deliveryNotes = (o['deliveryNotes'] ?? '').toString().trim();
    final revNotes = (o['revisionNotes'] ?? '').toString().trim();
    final feedback = (o['reviewFeedback'] ?? '').toString().trim();
    final rating = o['rating'];

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Icon(meta.icon, color: meta.fg, size: 22),
            const SizedBox(width: 8),
            Expanded(child: Text('Order #$num', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
            Text('₹$price', style: const TextStyle(color: Color(0xFF15803D), fontWeight: FontWeight.bold, fontSize: 17)),
          ],
        ),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: meta.bg, borderRadius: BorderRadius.circular(8)),
                  child: Text(meta.label, style: TextStyle(color: meta.fg, fontSize: 11.5, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 12),
                _detailRow('Category & Clip', '$cat • ${dur}s clip • Target ${eta}m'),
                _detailRow('Client', customerDisplay),
                _detailRow('Assigned Editor', editor),
                _detailRow('Source File', file),
                _detailRow('Created At', _formatDate(o['createdAt'])),
                const Divider(height: 18),
                const Text('Client Instructions', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF4B5563))),
                const SizedBox(height: 4),
                Text(instructions, style: const TextStyle(fontSize: 13, color: Color(0xFF111827))),
                if (revNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('Revision Notes', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFFB91C1C))),
                  const SizedBox(height: 4),
                  Text(revNotes, style: const TextStyle(fontSize: 12.5, color: Color(0xFF7F1D1D))),
                ],
                if (deliveryNotes.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  const Text('Editor Delivery Notes', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF7E22CE))),
                  const SizedBox(height: 4),
                  Text(deliveryNotes, style: const TextStyle(fontSize: 12.5, color: Color(0xFF374151))),
                ],
                if (feedback.isNotEmpty || rating != null) ...[
                  const SizedBox(height: 10),
                  const Text('Client Rating & Review', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                  const SizedBox(height: 4),
                  Text('${rating ?? 5} ★ — $feedback', style: const TextStyle(fontSize: 12.5, color: Color(0xFF111827))),
                ],
                const Divider(height: 18),
                _detailRow('Escrow Status', (o['paymentStatus'] ?? 'PAID_HELD').toString()),
                if (o['platformFee'] != null) _detailRow('Platform Fee (10%)', '₹${o['platformFee']}'),
                if (o['editorNetAmount'] != null) _detailRow('Editor Net Payout', '₹${o['editorNetAmount']}'),
                if ((o['disputeReason'] ?? '').toString().trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('DISPUTE REASON', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: Color(0xFFB91C1C))),
                        const SizedBox(height: 4),
                        Text(o['disputeReason'].toString(), style: const TextStyle(fontSize: 12.5, color: Color(0xFF7F1D1D))),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if ((o['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED') ...[
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _resolveDispute(num, 'REFUND_CLIENT', 'Admin refunded client dispute');
              },
              icon: const Icon(Icons.replay_rounded, size: 16),
              label: Text('Refund ₹$price to Client'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F766E), foregroundColor: Colors.white),
            ),
            ElevatedButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                _resolveDispute(num, 'RELEASE_EDITOR', 'Admin released payment to editor');
              },
              icon: const Icon(Icons.check_circle_rounded, size: 16),
              label: const Text('Release to Editor'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), foregroundColor: Colors.white),
            ),
          ],
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _detailRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text('$k:', style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280), fontWeight: FontWeight.w600)),
          ),
          Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5, color: Color(0xFF111827), fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tabs = ['Overview', 'Orders', 'Editors', 'Users', 'Categories', 'Promos & Payouts', 'Profile'];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 820;

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _handleAdminBack();
          },
          child: Scaffold(
          backgroundColor: const Color(0xFFF3F4F6),
          appBar: AppBar(
            backgroundColor: const Color(0xFF1B4D3E),
            foregroundColor: Colors.white,
            elevation: 0,
            title: Row(
              children: [
                const Icon(Icons.admin_panel_settings_rounded, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'EditGo Admin • ${tabs[_selectedIndex]}',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      '$_adminName • Live DB',
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh Live DB',
                onPressed: () => _fetchAll(),
              ),
            ],
          ),
          body: _isLoading
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF1B4D3E)))
              : Row(
                  children: [
                    if (isDesktop)
                      Container(
                        width: 220,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(right: BorderSide(color: Color(0xFFE5E7EB))),
                        ),
                        child: Column(
                          children: [
                            const SizedBox(height: 12),
                            _sideNavItem(0, Icons.dashboard_rounded, 'Overview', null),
                            _sideNavItem(1, Icons.receipt_long_rounded, 'Orders', '${_orders.length}'),
                            _sideNavItem(2, Icons.movie_filter_rounded, 'Editors', '${_overview['pendingKycEditors'] ?? 0} KYC / ${_editors.length}'),
                            _sideNavItem(3, Icons.group_rounded, 'Users', '${_users.length}'),
                            _sideNavItem(4, Icons.category_rounded, 'Categories', '${_services.length}'),
                            _sideNavItem(5, Icons.tune_rounded, 'Promos & Payouts', '${_promos.length}'),
                            const Spacer(),
                            const Divider(height: 1),
                            _sideNavItem(6, Icons.person_rounded, 'Admin Profile', null),
                            const SizedBox(height: 10),
                          ],
                        ),
                      ),
                    Expanded(
                      child: EdgeSwipeBackScope(
                        enabled: true,
                        onSwipeBack: _handleAdminBack,
                        child: Column(
                        children: [
                          if (_error != null)
                            Container(
                              width: double.infinity,
                              color: const Color(0xFFFEE2E2),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                              child: Row(
                                children: [
                                  const Icon(Icons.cloud_off_rounded, color: Color(0xFFB91C1C), size: 18),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12))),
                                  TextButton(onPressed: _fetchAll, child: const Text('Retry')),
                                ],
                              ),
                            ),
                          Expanded(
                            child: IndexedStack(
                              index: _selectedIndex,
                              children: [
                                _buildOverviewTab(),
                                _buildOrdersTab(),
                                _buildEditorsTab(),
                                _buildUsersTab(),
                                _buildCategoriesTab(),
                                _buildPromosPayoutsTab(),
                                _buildProfileTab(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                  ],
                ),
          bottomNavigationBar: isDesktop
              ? null
              : BottomNavigationBar(
                  currentIndex: _selectedIndex,
                  onTap: _switchTab,
                  type: BottomNavigationBarType.fixed,
                  selectedItemColor: const Color(0xFF1B4D3E),
                  unselectedItemColor: const Color(0xFF6B7280),
                  selectedFontSize: 10,
                  unselectedFontSize: 9.5,
                  items: const [
                    BottomNavigationBarItem(icon: Icon(Icons.dashboard_rounded), label: 'Overview'),
                    BottomNavigationBarItem(icon: Icon(Icons.receipt_long_rounded), label: 'Orders'),
                    BottomNavigationBarItem(icon: Icon(Icons.movie_filter_rounded), label: 'Editors'),
                    BottomNavigationBarItem(icon: Icon(Icons.group_rounded), label: 'Users'),
                    BottomNavigationBarItem(icon: Icon(Icons.category_rounded), label: 'Categories'),
                    BottomNavigationBarItem(icon: Icon(Icons.tune_rounded), label: 'Promos'),
                    BottomNavigationBarItem(icon: Icon(Icons.person_rounded), label: 'Profile'),
                  ],
                ),
        ),
        );
      },
    );
  }

  Widget _sideNavItem(int idx, IconData icon, String label, String? badgeText) {
    final selected = _selectedIndex == idx;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: InkWell(
        onTap: () => _switchTab(idx),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFD1FAE5) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              Icon(icon, size: 19, color: selected ? const Color(0xFF1B4D3E) : const Color(0xFF6B7280)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    color: selected ? const Color(0xFF1B4D3E) : const Color(0xFF374151),
                  ),
                ),
              ),
              if (badgeText != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: selected ? const Color(0xFF1B4D3E) : const Color(0xFFE5E7EB),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    badgeText,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: selected ? Colors.white : const Color(0xFF374151),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOverviewTab() {
    final totalOrderValue = (_overview['totalOrderValue'] ?? 0).toString();
    final completedRev = (_overview['completedRevenue'] ?? 0).toString();
    final totalOrders = (_overview['totalOrders'] ?? _orders.length).toString();
    final activeOrders = (_overview['activeOrders'] ?? 0).toString();
    final onlineEditors = (_overview['onlineEditors'] ?? 0).toString();
    final totalEditors = (_overview['totalEditors'] ?? _editors.length).toString();
    final totalUsers = (_overview['totalUsers'] ?? _users.length).toString();
    final totalPayouts = (_overview['totalPayouts'] ?? 0).toString();
    final activePromos = (_overview['activePromos'] ?? 0).toString();
    final escrowHeldTotal = (_overview['escrowHeldTotal'] ?? 0).toString();
    final platformCommission = (_overview['platformCommissionEarned'] ?? 0).toString();
    final refundedTotal = (_overview['refundedTotal'] ?? 0).toString();
    final disputedCount = (_overview['disputedCount'] ?? 0).toString();

    return RefreshIndicator(
      color: const Color(0xFF1B4D3E),
      onRefresh: () => _fetchAll(),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              _kpiTile('Admin Escrow Pool (Held)', '₹$escrowHeldTotal', 'Safe hold • Released only on client approve', Icons.shield_rounded, const Color(0xFF0F766E)),
              _kpiTile('Platform Commission (10%)', '₹$platformCommission', 'Completed revenue: ₹$completedRev', Icons.account_balance_rounded, const Color(0xFF15803D)),
              _kpiTile('Escrow Disputes', disputedCount, 'Refunded total: ₹$refundedTotal', Icons.gavel_rounded, const Color(0xFFDC2626)),
              _kpiTile('Live Orders', totalOrders, '$activeOrders active • Pipeline ₹$totalOrderValue', Icons.receipt_long_rounded, const Color(0xFFEA580C)),
              _kpiTile('Verified Editors', '$onlineEditors / $totalEditors', 'Online & ready now', Icons.movie_filter_rounded, const Color(0xFF1B4D3E)),
              _kpiTile('Pending KYC Reviews', '${_overview['pendingKycEditors'] ?? 0}', 'Aadhaar + Photo + 5 Videos waiting', Icons.verified_user_rounded, const Color(0xFFB45309)),
              _kpiTile('Registered Accounts', totalUsers, 'Clients + Editors + Admins', Icons.group_rounded, const Color(0xFF7C3AED)),
              _kpiTile('Total Payouts Settled', '₹$totalPayouts', '${_payouts.length} IMPS transactions', Icons.account_balance_wallet_rounded, const Color(0xFF0F172A)),
              _kpiTile('Active Promos', activePromos, '${_promos.length} total codes in DB', Icons.local_offer_rounded, const Color(0xFFD97706)),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('RECENT LIVE ORDERS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF4B5563), letterSpacing: 0.6)),
              TextButton(
                onPressed: () => setState(() => _selectedIndex = 1),
                child: const Text('Manage All Orders →', style: TextStyle(color: Color(0xFF1B4D3E), fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_orders.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No orders in database yet.')))
          else
            _ordersGrid(_orders.take(4).toList()),
        ],
      ),
    );
  }

  Widget _kpiTile(String title, String value, String subtitle, IconData icon, Color accent) {
    return LayoutBuilder(
      builder: (context, _) {
        final availW = MediaQuery.of(context).size.width >= 820
            ? MediaQuery.of(context).size.width - 260
            : MediaQuery.of(context).size.width - 40;
        final cols = availW > 850 ? 3 : (availW > 520 ? 2 : 1);
        final w = (availW - ((cols - 1) * 12)) / cols;
        return Container(
          width: w.clamp(220.0, 420.0),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE5E7EB)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                    child: Icon(icon, size: 18, color: accent),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: Color(0xFF4B5563))),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: accent)),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(fontSize: 11.5, color: Color(0xFF6B7280))),
            ],
          ),
        );
      },
    );
  }

  Widget _buildOrdersTab() {
    final filterDefs = [
      ('ALL', 'All (${_orders.length})'),
      ('MATCHING', 'Finding Editor (${_orders.where((o) => o['status'] == 'MATCHING').length})'),
      ('ASSIGNED', 'Assigned (${_orders.where((o) => o['status'] == 'ASSIGNED').length})'),
      ('IN_PROGRESS', 'Editing (${_orders.where((o) => o['status'] == 'IN_PROGRESS').length})'),
      ('DRAFT_SUBMITTED', 'Draft Ready (${_orders.where((o) => o['status'] == 'DRAFT_SUBMITTED').length})'),
      ('REVISION_REQUESTED', 'Revisions (${_orders.where((o) => o['status'] == 'REVISION_REQUESTED').length})'),
      ('DISPUTED', 'Disputed (${_orders.where((o) => (o['paymentStatus'] ?? '').toString().toUpperCase() == 'DISPUTED').length})'),
      ('COMPLETED', 'Completed (${_orders.where((o) => o['status'] == 'COMPLETED').length})'),
    ];

    final q = _orderSearch.trim().toLowerCase();
    final filtered = _orders.where((o) {
      if (_orderFilter == 'DISPUTED') {
        if ((o['paymentStatus'] ?? '').toString().toUpperCase() != 'DISPUTED') return false;
      } else if (_orderFilter != 'ALL' && o['status'] != _orderFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        final hay = '${o['orderNumber']} ${o['categoryName']} ${o['assignedEditorName']} ${o['customerName']} ${o['customerEmail']}'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
          ),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _orderSearchCtrl,
                        onChanged: (v) => setState(() => _orderSearch = v),
                        decoration: InputDecoration(
                          hintText: 'Search by order #EDG-, editor, client, or category...',
                          hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF9CA3AF)),
                          prefixIcon: const Icon(Icons.search_rounded, size: 19),
                          filled: true,
                          fillColor: const Color(0xFFF3F4F6),
                          contentPadding: EdgeInsets.zero,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: filterDefs.map((f) {
                    final sel = _orderFilter == f.$1;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(f.$2),
                        selected: sel,
                        selectedColor: const Color(0xFFD1FAE5),
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: sel ? FontWeight.bold : FontWeight.w500,
                          color: sel ? const Color(0xFF1B4D3E) : const Color(0xFF374151),
                        ),
                        onSelected: (_) => setState(() => _orderFilter = f.$1),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            color: const Color(0xFF1B4D3E),
            onRefresh: () => _fetchAll(),
            child: filtered.isEmpty
                ? const Center(child: Text('No orders match your filter'))
                : SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(18),
                    child: _ordersGrid(filtered),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _ordersGrid(List<Map<String, dynamic>> list) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final twoCols = constraints.maxWidth >= 780;
        if (!twoCols) {
          return Column(children: list.map(_orderCard).toList());
        }
        final cardW = (constraints.maxWidth - 14) / 2;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: list.map((o) => SizedBox(width: cardW, child: _orderCard(o))).toList(),
        );
      },
    );
  }

  Widget _orderCard(Map<String, dynamic> o) {
    final num = (o['orderNumber'] ?? '').toString();
    final cat = (o['categoryName'] ?? 'Reel').toString();
    final dur = (o['videoDurationSeconds'] ?? 0).toString();
    final eta = (o['estimatedDeliveryMinutes'] ?? 20).toString();
    final status = (o['status'] ?? 'UNKNOWN').toString();
    final meta = _statusMeta(status);
    final price = (o['totalPrice'] ?? 0).toString();
    final editor = (o['assignedEditorName'] ?? 'Unassigned').toString();
    final customerName = (o['customerName'] ?? '').toString().trim();
    final customerEmail = (o['customerEmail'] ?? '').toString().trim();
    final customerLabel = customerName.isNotEmpty
        ? customerName
        : (customerEmail.isNotEmpty ? customerEmail : 'Marketplace Order');
    final instructions = (o['instructions'] ?? '').toString().trim();
    final isClosed = status == 'COMPLETED' || status == 'CANCELLED';

    return Card(
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: isClosed ? const Color(0xFFD1FAE5) : const Color(0xFFE5E7EB)),
      ),
      elevation: 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openOrderDetailsDialog(o),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Order ID + Human-Readable Status Badge + Price
              Row(
                children: [
                  Text('#$num', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF111827))),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(color: meta.bg, borderRadius: BorderRadius.circular(6)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(meta.icon, size: 12, color: meta.fg),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              meta.label,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.bold, color: meta.fg),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('₹$price', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Color(0xFF15803D))),
                ],
              ),
              const SizedBox(height: 10),
              // Info chips
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _miniTag(Icons.movie_creation_outlined, '$cat (${dur}s)'),
                  _miniTag(Icons.timer_outlined, '${eta}m SLA'),
                  _miniTag(Icons.person_outline_rounded, customerLabel),
                  _miniTag(Icons.cut_rounded, editor),
                  _miniTag(Icons.shield_rounded, (o['paymentStatus'] ?? 'PAID_HELD').toString()),
                ],
              ),
              if (instructions.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  instructions,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF6B7280)),
                ),
              ],
              const SizedBox(height: 12),
              // Clean Action Row
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openOrderDetailsDialog(o),
                    icon: const Icon(Icons.visibility_outlined, size: 15),
                    label: const Text('View Details', style: TextStyle(fontSize: 12)),
                  ),
                  if (!isClosed)
                    OutlinedButton.icon(
                      onPressed: _editors.isEmpty
                          ? null
                          : () async {
                              final picked = await showDialog<String>(
                                context: context,
                                builder: (ctx) => SimpleDialog(
                                  title: Text('Assign Editor for #$num'),
                                  children: _editors.map((ed) {
                                    final edName = (ed['name'] ?? '').toString();
                                    return SimpleDialogOption(
                                      onPressed: () => Navigator.pop(ctx, edName),
                                      child: Text('$edName (${ed['status'] ?? 'ONLINE'})'),
                                    );
                                  }).toList(),
                                ),
                              );
                              if (picked != null) _reassignOrder(num, picked);
                            },
                      icon: const Icon(Icons.swap_horiz_rounded, size: 15),
                      label: const Text('Reassign', style: TextStyle(fontSize: 12)),
                    ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      const opts = ['MATCHING', 'ASSIGNED', 'IN_PROGRESS', 'DRAFT_SUBMITTED', 'COMPLETED', 'CANCELLED'];
                      final picked = await showDialog<String>(
                        context: context,
                        builder: (ctx) => SimpleDialog(
                          title: Text('Change Status for #$num'),
                          children: opts
                              .map((s) => SimpleDialogOption(
                                    onPressed: () => Navigator.pop(ctx, s),
                                    child: Text('${_statusMeta(s).label} ($s)'),
                                  ))
                              .toList(),
                        ),
                      );
                      if (picked != null) _updateOrderStatus(num, picked);
                    },
                    icon: const Icon(Icons.edit_note_rounded, size: 15),
                    label: const Text('Status', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniTag(IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: const Color(0xFF4B5563)),
          const SizedBox(width: 4),
          Text(text, style: const TextStyle(fontSize: 11.5, color: Color(0xFF374151), fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  String _resolveMediaUrl(String? raw) {
    final val = (raw ?? '').trim();
    if (val.isEmpty) return '';
    if (val.startsWith('http')) return val;
    return '${ApiConfig.baseUrl}$val';
  }

  Future<void> _submitKycDecision({
    required int editorId,
    required String decision,
    bool grantCertified = false,
    String rejectionReason = '',
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final res = await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/admin/editors/$editorId/kyc-verify'),
        headers: _authHeaders,
        body: jsonEncode({
          'decision': decision,
          'grantCertifiedBadge': grantCertified,
          'rejectionReason': rejectionReason,
        }),
      );
      if (!mounted) return;
      if (res.statusCode == 200) {
        messenger.showSnackBar(
          SnackBar(
            backgroundColor: decision == 'APPROVE' ? const Color(0xFF15803D) : Colors.redAccent,
            content: Text(decision == 'APPROVE' ? 'Editor KYC Approved & Live on User Dashboard!' : 'KYC Rejected & notified editor.'),
          ),
        );
        _fetchAll(silent: true);
      } else {
        final body = jsonDecode(res.body);
        messenger.showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text((body['message'] ?? 'Verification failed').toString())),
        );
      }
    } catch (_) {
      if (mounted) {
        messenger.showSnackBar(const SnackBar(backgroundColor: Colors.redAccent, content: Text('Failed to submit KYC decision.')));
      }
    }
  }

  void _openKycReviewDialog(Map<String, dynamic> ed) {
    final int edId = (ed['id'] as num).toInt();
    final name = (ed['name'] ?? '').toString();
    final photoUrl = _resolveMediaUrl((ed['profilePhotoUrl'] ?? ed['avatar'])?.toString());
    final aadhaarUrl = _resolveMediaUrl(ed['aadhaarDocUrl']?.toString());
    final certUrl = _resolveMediaUrl(ed['certificateDocUrl']?.toString());
    final List<String> videos = (ed['portfolioVideoUrls'] is List)
        ? (ed['portfolioVideoUrls'] as List).map((e) => _resolveMediaUrl(e?.toString())).where((e) => e.isNotEmpty).toList()
        : [];
    final kycStatus = (ed['kycStatus'] ?? 'NOT_SUBMITTED').toString();
    bool grantCertified = certUrl.isNotEmpty && (ed['isCertified'] == true || kycStatus == 'PENDING');
    final reasonCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.verified_user_rounded, color: Color(0xFF1B4D3E)),
              const SizedBox(width: 8),
              Expanded(
                child: Text('KYC Verification • $name', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(ctx),
              ),
            ],
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF3F4F6),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 26,
                          backgroundColor: const Color(0xFFE5E7EB),
                          backgroundImage: photoUrl.isNotEmpty ? NetworkImage(photoUrl) : null,
                          child: photoUrl.isEmpty ? const Icon(Icons.person, color: Color(0xFF6B7280)) : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$name • ${ed['specialty'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5)),
                              Text('KYC Status: $kycStatus • Software: ${ed['software'] ?? ''}', style: const TextStyle(fontSize: 11.5, color: Color(0xFF4B5563))),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text('1. Uploaded Profile Photo', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  photoUrl.isEmpty
                      ? const Text('Not uploaded yet.', style: TextStyle(color: Colors.redAccent, fontSize: 12))
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: Image.network(photoUrl, height: 120, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Text('Photo attached')),
                        ),
                  const SizedBox(height: 14),
                  const Text('2. Uploaded Aadhaar Card', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  aadhaarUrl.isEmpty
                      ? const Text('Not uploaded yet.', style: TextStyle(color: Colors.redAccent, fontSize: 12))
                      : (aadhaarUrl.toLowerCase().endsWith('.pdf')
                          ? Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(color: const Color(0xFFFEF2F2), borderRadius: BorderRadius.circular(10)),
                              child: Text('Aadhaar PDF Uploaded: $aadhaarUrl', style: const TextStyle(fontSize: 11.5, color: Color(0xFF991B1B))),
                            )
                          : ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: Image.network(aadhaarUrl, height: 150, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Text('Aadhaar image attached')),
                            )),
                  const SizedBox(height: 14),
                  const Text('3. Optional Editor Certificate', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  if (certUrl.isEmpty)
                    const Text('No certificate uploaded (Optional — Editor can still be approved as VERIFIED PRO).', style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)))
                  else ...[
                    if (!certUrl.toLowerCase().endsWith('.pdf'))
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.network(certUrl, height: 130, fit: BoxFit.contain, errorBuilder: (_, _, _) => const Text('Certificate image attached')),
                      )
                    else
                      Text('Certificate PDF Uploaded: $certUrl', style: const TextStyle(fontSize: 11.5, color: Color(0xFF92400E))),
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      value: grantCertified,
                      activeColor: const Color(0xFFB45309),
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Grant "CERTIFIED EDITOR" Badge', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      subtitle: const Text('Verified editing certificate badge shown on User App', style: TextStyle(fontSize: 11)),
                      onChanged: (v) => setDlgState(() => grantCertified = v ?? false),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text('4. Sample Edited Portfolio Videos (${videos.length}/5)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                  const SizedBox(height: 6),
                  if (videos.isEmpty)
                    const Text('No sample videos uploaded yet.', style: TextStyle(color: Colors.redAccent, fontSize: 12))
                  else
                    ...List.generate(videos.length, (idx) {
                      return Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF9FAFB),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFE5E7EB)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.video_library_rounded, color: Color(0xFF1B4D3E), size: 18),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Sample Video #${idx + 1}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12))),
                            TextButton.icon(
                              onPressed: () {
                                showDialog(
                                  context: ctx,
                                  builder: (vCtx) => Dialog(
                                    backgroundColor: const Color(0xFF0F172A),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                    child: Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(maxWidth: 480),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Row(
                                              children: [
                                                Text('$name • Sample #${idx + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                                                const Spacer(),
                                                IconButton(icon: const Icon(Icons.close, color: Colors.white70), onPressed: () => Navigator.pop(vCtx)),
                                              ],
                                            ),
                                            AdminVideoPlayerWidget(videoUrl: videos[idx], height: 260),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.play_arrow_rounded, size: 16),
                              label: const Text('Watch', style: TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ],
                        ),
                      );
                    }),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Rejection Reason (Required only if rejecting)',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final reason = reasonCtrl.text.trim();
                Navigator.pop(ctx);
                await _submitKycDecision(
                  editorId: edId,
                  decision: 'REJECT',
                  rejectionReason: reason,
                );
              },
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: const Text('Reject KYC', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                Navigator.pop(ctx);
                await _submitKycDecision(
                  editorId: edId,
                  decision: 'APPROVE',
                  grantCertified: grantCertified,
                );
              },
              icon: const Icon(Icons.verified_rounded, size: 18),
              label: Text(grantCertified ? 'Approve & Grant Certified Badge' : 'Approve & Verify Editor'),
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF15803D), foregroundColor: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorsTab() {
    final filtered = _editors.where((ed) {
      if (_editorKycFilter == 'ALL') return true;
      return (ed['kycStatus'] ?? 'NOT_SUBMITTED').toString().toUpperCase() == _editorKycFilter;
    }).toList();

    final pendingCount = _editors.where((e) => (e['kycStatus'] ?? '').toString() == 'PENDING').length;

    return RefreshIndicator(
      color: const Color(0xFF1B4D3E),
      onRefresh: () => _fetchAll(),
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final chip in [
                {'key': 'ALL', 'label': 'All Editors (${_editors.length})'},
                {'key': 'PENDING', 'label': 'Pending KYC ($pendingCount)'},
                {'key': 'APPROVED', 'label': 'Approved'},
                {'key': 'REJECTED', 'label': 'Rejected'},
                {'key': 'NOT_SUBMITTED', 'label': 'Not Submitted'},
              ])
                ChoiceChip(
                  label: Text(chip['label']!, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  selected: _editorKycFilter == chip['key'],
                  selectedColor: const Color(0xFFDCFCE7),
                  onSelected: (_) => setState(() => _editorKycFilter = chip['key']!),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (filtered.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('No editors match this KYC filter.', style: TextStyle(color: Color(0xFF6B7280))),
              ),
            )
          else
            ...filtered.map((ed) {
              final name = (ed['name'] ?? '').toString();
              final isOnline = ed['isOnline'] == true;
              final status = (ed['status'] ?? 'OFFLINE').toString();
              final kycStatus = (ed['kycStatus'] ?? 'NOT_SUBMITTED').toString().toUpperCase();
              final isCertified = ed['isCertified'] == true;
              final hasCert = (ed['certificateDocUrl'] ?? '').toString().trim().isNotEmpty;
              final hasAadhaar = (ed['aadhaarDocUrl'] ?? '').toString().trim().isNotEmpty;
              final photoUrl = _resolveMediaUrl((ed['profilePhotoUrl'] ?? ed['avatar'])?.toString());
              final vidCount = (ed['portfolioVideoUrls'] is List) ? (ed['portfolioVideoUrls'] as List).length : (ed['sampleVideosCount'] ?? 0);

              final kycBg = kycStatus == 'APPROVED'
                  ? const Color(0xFFDCFCE7)
                  : (kycStatus == 'PENDING'
                      ? const Color(0xFFFEF3C7)
                      : (kycStatus == 'REJECTED' ? const Color(0xFFFEE2E2) : const Color(0xFFF3F4F6)));
              final kycFg = kycStatus == 'APPROVED'
                  ? const Color(0xFF166534)
                  : (kycStatus == 'PENDING'
                      ? const Color(0xFF92400E)
                      : (kycStatus == 'REJECTED' ? const Color(0xFF991B1B) : const Color(0xFF4B5563)));

              return Card(
                color: Colors.white,
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFE5E7EB))),
                elevation: 0,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            radius: 22,
                            backgroundColor: const Color(0xFFF3F4F6),
                            backgroundImage: photoUrl.isNotEmpty ? NetworkImage(photoUrl) : null,
                            child: photoUrl.isEmpty ? Text(name.isNotEmpty ? name[0].toUpperCase() : 'E', style: const TextStyle(fontWeight: FontWeight.bold)) : null,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(color: kycBg, borderRadius: BorderRadius.circular(6)),
                                      child: Text('KYC: $kycStatus', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: kycFg)),
                                    ),
                                    if (isCertified)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                        decoration: BoxDecoration(color: const Color(0xFFFEF3C7), borderRadius: BorderRadius.circular(6)),
                                        child: const Text('CERTIFIED EDITOR', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF92400E))),
                                      ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: status == 'OFFLINE'
                                            ? const Color(0xFFE5E7EB)
                                            : (status == 'BUSY' ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7)),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${ed['badge'] ?? 'PRO'} • ★ ${ed['rating'] ?? 5.0} • Videos: $vidCount/5 • Aadhaar: ${hasAadhaar ? "Uploaded" : "Missing"}${hasCert ? " • Certificate Attached" : ""}',
                                  style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          ElevatedButton.icon(
                            onPressed: () => _openKycReviewDialog(ed),
                            icon: const Icon(Icons.fact_check_rounded, size: 16),
                            label: Text(kycStatus == 'PENDING' ? 'Verify KYC & 5 Videos' : 'Review KYC & Videos', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: kycStatus == 'PENDING' ? const Color(0xFFB45309) : const Color(0xFF1B4D3E),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, color: Color(0xFF1B4D3E)),
                            tooltip: 'Edit Badge / Rate',
                            onPressed: () => _editEditorDialog(ed),
                          ),
                          const Spacer(),
                          Switch(
                            value: isOnline && kycStatus == 'APPROVED',
                            activeThumbColor: const Color(0xFF16A34A),
                            onChanged: kycStatus == 'APPROVED' ? (v) => _toggleEditorDuty(name, v) : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildUsersTab() {
    return RefreshIndicator(
      color: const Color(0xFF1B4D3E),
      onRefresh: () => _fetchAll(),
      child: ListView.builder(
        padding: const EdgeInsets.all(18),
        itemCount: _users.length,
        itemBuilder: (_, i) {
          final u = _users[i];
          final role = (u['role'] ?? 'ROLE_USER').toString();
          return Card(
            color: Colors.white,
            margin: const EdgeInsets.only(bottom: 8),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE5E7EB))),
            elevation: 0,
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFD1FAE5),
                child: Text(
                  (u['name'] ?? 'U').toString().isNotEmpty ? (u['name'] ?? 'U').toString()[0].toUpperCase() : 'U',
                  style: const TextStyle(color: Color(0xFF1B4D3E), fontWeight: FontWeight.bold),
                ),
              ),
              title: Text((u['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('${u['email'] ?? ''} • Wallet: ₹${((u['walletBalance'] is num) ? (u['walletBalance'] as num).toInt() : 0)}', style: const TextStyle(fontSize: 12)),
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: role == 'ROLE_ADMIN'
                      ? const Color(0xFFFEE2E2)
                      : (role == 'ROLE_EDITOR' ? const Color(0xFFD1FAE5) : const Color(0xFFFFEDD5)),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(role, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ),
          );
        },
      ),
    );
  }

  Color _parseColorHex(String? hex, Color fallback) {
    if (hex == null || hex.isEmpty) return fallback;
    final clean = hex.replaceFirst('0x', '').replaceFirst('#', '');
    final v = int.tryParse(clean, radix: 16);
    return v != null ? Color(v) : fallback;
  }

  Widget _buildCategoriesTab() {
    return RefreshIndicator(
      onRefresh: () => _fetchAll(),
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'CATEGORIES & CARD IMAGES',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF1B4D3E)),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Upload PNG/JPG images, add new categories & manage pricing — syncs live to User App Home (Top 9) & View All.',
                      style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: () => _openCategoryEditorDialog(),
                icon: const Icon(Icons.add_photo_alternate_rounded, size: 17),
                label: const Text('Add Category'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1B4D3E),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ...List.generate(_services.length, (idx) {
            final svc = _services[idx];
            final title = (svc['title'] ?? '').toString();
            final minP = (svc['minPrice'] ?? svc['basePrice'] ?? 25) as num;
            final maxP = (svc['maxPrice'] ?? 65) as num;
            final maxSec = (svc['maxDurationSeconds'] ?? 180) as num;
            final maxMins = (maxSec / 60).clamp(1, 120);
            final maxMinsLabel = maxMins % 1 == 0 ? '${maxMins.toInt()}m' : '${maxMins.toStringAsFixed(1)}m';
            final eta = (svc['etaMinutes'] ?? 20) as num;
            final active = svc['isActive'] == true;
            final imgUrl = (svc['imageUrl'] ?? '').toString().trim();
            final fullImgUrl = imgUrl.isNotEmpty
                ? (imgUrl.startsWith('http') ? imgUrl : '${ApiConfig.baseUrl}$imgUrl')
                : '';
            final bgColor = _parseColorHex(svc['bgColorHex']?.toString(), const Color(0xFFF9C80E));
            final fgColor = _parseColorHex(svc['fgColorHex']?.toString(), Colors.white);
            final slotLabel = idx < 9 ? 'Home 3x3 (#${idx + 1})' : 'View All (#${idx + 1})';

            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 10),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Container(
                      width: 68,
                      height: 80,
                      decoration: BoxDecoration(
                        color: bgColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.black12),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(11),
                        child: fullImgUrl.isNotEmpty
                            ? Image.network(
                                fullImgUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => Center(child: Icon(Icons.movie_filter_rounded, color: fgColor)),
                              )
                            : Center(child: Icon(Icons.category_rounded, color: fgColor, size: 26)),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: idx < 9 ? const Color(0xFFD1FAE5) : const Color(0xFFE0E7FF),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  slotLabel,
                                  style: TextStyle(
                                    color: idx < 9 ? const Color(0xFF065F46) : const Color(0xFF3730A3),
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            '₹${minP.toInt()} – ₹${maxP.toInt()} • Max $maxMinsLabel • ETA ${eta.toInt()}m',
                            style: const TextStyle(fontSize: 12.5, color: Color(0xFF4B5563), fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            fullImgUrl.isNotEmpty ? 'Image: Uploaded' : 'Image: Studio Vector Card (Tap Edit to Upload PNG/JPG)',
                            style: TextStyle(
                              fontSize: 11,
                              color: fullImgUrl.isNotEmpty ? const Color(0xFF15803D) : const Color(0xFF9CA3AF),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _openCategoryEditorDialog(svc: svc),
                      icon: const Icon(Icons.upload_file_rounded, size: 16),
                      label: const Text('Edit / Upload'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF1B4D3E),
                        side: const BorderSide(color: Color(0xFF1B4D3E)),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Switch(
                      value: active,
                      activeThumbColor: const Color(0xFF16A34A),
                      onChanged: (_) => _toggleServiceActive(svc),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFB91C1C)),
                      tooltip: 'Delete Category',
                      onPressed: () => _deleteService(svc),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPromosPayoutsTab() {
    return RefreshIndicator(
      color: const Color(0xFF1B4D3E),
      onRefresh: () => _fetchAll(),
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const Text(
            'CATEGORY PRICING & VIDEO LIMITS (ADMIN CONTROLLED)',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF1B4D3E)),
          ),
          const SizedBox(height: 4),
          const Text(
            'Set Start–End price and max upload duration (mins). User orders auto-calculate price strictly by uploaded video length.',
            style: TextStyle(fontSize: 11.5, color: Color(0xFF6B7280)),
          ),
          const SizedBox(height: 10),
          ..._services.map((svc) {
            final minP = (svc['minPrice'] ?? svc['basePrice'] ?? 25) as num;
            final maxP = (svc['maxPrice'] ?? 65) as num;
            final maxSec = (svc['maxDurationSeconds'] ?? 180) as num;
            final maxMins = (maxSec / 60).clamp(1, 120);
            final eta = (svc['etaMinutes'] ?? 20) as num;
            final active = svc['isActive'] == true;
            final oneMinQuote = (minP + ((maxP - minP) * (60 / max(1, maxSec.toInt())).clamp(0.0, 1.0))).round();
            final maxMinsLabel = maxMins % 1 == 0 ? '${maxMins.toInt()}m' : '${maxMins.toStringAsFixed(1)}m';
            return Card(
              color: Colors.white,
              margin: const EdgeInsets.only(bottom: 8),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: Color(0xFFE5E7EB)),
              ),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                title: Row(
                  children: [
                    Text((svc['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFD1FAE5), borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        '₹${minP.toInt()} – ₹${maxP.toInt()}',
                        style: const TextStyle(color: Color(0xFF065F46), fontWeight: FontWeight.bold, fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(8)),
                      child: Text(
                        'Max $maxMinsLabel',
                        style: const TextStyle(color: Color(0xFFC2410C), fontWeight: FontWeight.bold, fontSize: 11),
                      ),
                    ),
                  ],
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '1m clip → ₹$oneMinQuote • Max $maxMinsLabel → ₹${maxP.toInt()} • ETA ${eta.toInt()}m',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF4B5563)),
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit_rounded, color: Color(0xFF1B4D3E)),
                      tooltip: 'Edit Pricing & Max Limit',
                      onPressed: () => _editServicePricingDialog(svc),
                    ),
                    Switch(
                      value: active,
                      activeThumbColor: const Color(0xFF16A34A),
                      onChanged: (_) => _toggleServiceActive(svc),
                    ),
                  ],
                ),
              ),
            );
          }),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('PROMO CODES (LIVE DB)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF4B5563))),
              ElevatedButton.icon(
                onPressed: _createPromoDialog,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('New Promo'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF1B4D3E), foregroundColor: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ..._promos.map((p) {
            final active = p['isActive'] == true;
            return Card(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE5E7EB))),
              child: ListTile(
                title: Text('${p['code']} • Flat ₹${p['discountAmount']} OFF', style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text('Min Order: ₹${p['minOrderAmount']}'),
                trailing: Switch(
                  value: active,
                  activeThumbColor: const Color(0xFF16A34A),
                  onChanged: (_) => _togglePromo((p['id'] as num).toInt()),
                ),
              ),
            );
          }),
          const SizedBox(height: 18),
          const Text('ALL EDITOR PAYOUT SETTLEMENTS', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF4B5563))),
          const SizedBox(height: 8),
          if (_payouts.isEmpty)
            const Card(child: Padding(padding: EdgeInsets.all(14), child: Text('No payouts recorded yet.')))
          else
            ..._payouts.map((pay) => Card(
                  color: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0xFFE5E7EB))),
                  child: ListTile(
                    leading: const Icon(Icons.account_balance_wallet_rounded, color: Color(0xFF15803D)),
                    title: Text('${pay['editorName']} • ₹${pay['amount']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: Text('${pay['upiId']} • Ref: ${pay['bankReference'] ?? pay['transactionRef']}'),
                    trailing: Text((pay['status'] ?? 'SETTLED').toString(), style: const TextStyle(color: Color(0xFF15803D), fontWeight: FontWeight.bold, fontSize: 11)),
                  ),
                )),
        ],
      ),
    );
  }

  Widget _buildProfileTab() {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        Card(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE5E7EB))),
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 28,
                  backgroundColor: Color(0xFF1B4D3E),
                  child: Icon(Icons.admin_panel_settings_rounded, color: Colors.white, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_adminName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                      Text(widget.adminEmail, style: const TextStyle(fontSize: 13, color: Color(0xFF6B7280))),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: const Color(0xFFD1FAE5), borderRadius: BorderRadius.circular(6)),
                        child: const Text('ROLE_ADMIN • FULL ACCESS', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF15803D))),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, color: Color(0xFF1B4D3E)),
                  onPressed: _editAdminNameDialog,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE5E7EB))),
          child: ListTile(
            leading: const Icon(Icons.logout_rounded, color: Colors.redAccent),
            title: const Text('Sign Out of Admin Console', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            subtitle: Text('Signed in as ${widget.adminEmail}'),
            onTap: _signOut,
          ),
        ),
      ],
    );
  }
}
