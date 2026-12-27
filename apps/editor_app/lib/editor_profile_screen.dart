import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'session/session_storage.dart';
import 'editor_auth_screen.dart';
import 'editor_analytics_screen.dart';
import 'creator_tier_perks_screen.dart';
import 'editor_kyc_screen.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class EditorProfileScreen extends StatefulWidget {
  final String editorName;
  final String editorEmail;
  final bool embedded;
  final VoidCallback? onProfileUpdated;

  const EditorProfileScreen({
    super.key,
    required this.editorName,
    this.editorEmail = '',
    this.embedded = false,
    this.onProfileUpdated,
  });

  @override
  State<EditorProfileScreen> createState() => _EditorProfileScreenState();
}

class _EditorProfileScreenState extends State<EditorProfileScreen> {
  static const _canvasBg = Color(0xFFF6F1EC);
  static const _cardBg = Color(0xFFFFFDF9);
  static const _innerBg = Color(0xFFF6F1EC);
  static const _border = Color(0xFFE7DFD8);
  static const _ink = Color(0xFF1F1619);
  static const _muted = Color(0xFF5C4D52);
  static const _accent = Color(0xFF881337);

  bool _isLoading = true;
  String _email = '';
  String _badge = 'PRO';
  String _status = 'ONLINE';
  bool _isOnDuty = false;
  String _busyRate = '';
  String _specialty = '';
  List<String> _tools = [];
  String _languages = '';
  String _experience = '';
  String _speed = '';
  double _rating = 0.0;
  int _reviewCount = 0;
  int _completedOrders = 0;
  String _kycStatus = 'APPROVED';
  bool _isCertified = false;
  String? _profilePhotoUrl;
  int _portfolioCount = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _email = widget.editorEmail;
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    }
    try {
      final token = await EditorSessionStorage.read('jwt_token');
      if (_email.isEmpty && token != null && token.isNotEmpty) {
        final meRes = await AuthHttp.get(
          Uri.parse('${ApiConfig.baseUrl}/api/auth/me'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 30));
        if (meRes.statusCode == 200) {
          final me = jsonDecode(meRes.body);
          _email = (me['email'] ?? '').toString();
        }
      }

      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}'))
          .timeout(const Duration(seconds: 30));

      if (res.statusCode == 200) {
        final p = jsonDecode(res.body);
        final rawTools = (p['software'] ?? '').toString();
        if (mounted) {
          setState(() {
            _badge = (p['badge'] ?? 'PRO').toString();
            _status = (p['status'] ?? 'ONLINE').toString();
            _isOnDuty = p['isOnline'] != false && _status != 'OFFLINE';
            _busyRate = (p['busyRate'] ?? 'Ready to start immediately').toString();
            _rating = (p['rating'] is num) ? (p['rating'] as num).toDouble() : 0.0;
            _reviewCount = (p['reviewCount'] is num) ? (p['reviewCount'] as num).toInt() : 0;
            _completedOrders = (p['completedOrders'] is num) ? (p['completedOrders'] as num).toInt() : 0;
            _specialty = (p['specialty'] ?? 'Reels & Shorts Creator').toString();
            _tools = rawTools.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
            _languages = (p['languages'] ?? 'Tamil, English').toString();
            _experience = (p['experience'] ?? '2 yrs exp').toString();
            _speed = (p['speed'] ?? '20-25 mins delivery').toString();
            _kycStatus = (p['kycStatus'] ?? 'NOT_SUBMITTED').toString();
            _isCertified = p['isCertified'] == true;
            final rawPhoto = (p['profilePhotoUrl'] ?? p['avatar'] ?? '').toString().trim();
            _profilePhotoUrl = rawPhoto.isEmpty ? null : (rawPhoto.startsWith('http') ? rawPhoto : '${ApiConfig.baseUrl}$rawPhoto');
            final rawVids = p['portfolioVideoUrls'];
            _portfolioCount = rawVids is List ? rawVids.length : ((p['sampleVideosCount'] is num) ? (p['sampleVideosCount'] as num).toInt() : 0);
            _isLoading = false;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _error = 'Failed to load profile (HTTP ${res.statusCode})';
          });
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _error = 'Cannot connect to backend (localhost:8080).';
        });
      }
    }
  }

  Future<void> _toggleDuty(bool val) async {
    setState(() => _isOnDuty = val);
    try {
      final res = await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}/duty'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'isOnDuty': val}),
      );
      if (res.statusCode == 200) {
        final p = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _status = (p['status'] ?? (val ? 'ONLINE' : 'OFFLINE')).toString();
            _busyRate = (p['busyRate'] ?? '').toString();
          });
          widget.onProfileUpdated?.call();
        }
      }
    } catch (_) {}
  }

  Future<void> _openEditModal() async {
    final specialtyCtrl = TextEditingController(text: _specialty);
    final toolsCtrl = TextEditingController(text: _tools.join(', '));
    final langsCtrl = TextEditingController(text: _languages);
    final expCtrl = TextEditingController(text: _experience);
    final speedCtrl = TextEditingController(text: _speed);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _cardBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Row(
          children: [
            Icon(Icons.edit_note_rounded, color: _accent, size: 22),
            SizedBox(width: 8),
            Text('Edit Studio Details', style: TextStyle(color: _ink, fontSize: 16, fontWeight: FontWeight.bold)),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _modalField(specialtyCtrl, 'Specialty (e.g. Fast Hooks & Reels)'),
                const SizedBox(height: 10),
                _modalField(toolsCtrl, 'Editing Tools (comma separated)'),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _modalField(langsCtrl, 'Languages')),
                    const SizedBox(width: 10),
                    Expanded(child: _modalField(expCtrl, 'Experience')),
                  ],
                ),
                const SizedBox(height: 10),
                _modalField(speedCtrl, 'Delivery Speed'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: _muted)),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.check_rounded, size: 17),
            label: const Text('Save Changes'),
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: _cardBg,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );

    if (saved != true) return;

    try {
      final res = await AuthHttp.put(
        Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'specialty': specialtyCtrl.text.trim(),
          'software': toolsCtrl.text.trim(),
          'languages': langsCtrl.text.trim(),
          'experience': expCtrl.text.trim(),
          'speed': speedCtrl.text.trim(),
        }),
      );
      if (mounted) {
        if (res.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(backgroundColor: Color(0xFF881337), content: Text('Profile updated!')),
          );
          await _loadProfile();
          widget.onProfileUpdated?.call();
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(backgroundColor: Colors.redAccent, content: Text('Update failed (${res.statusCode})')),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(backgroundColor: Colors.redAccent, content: Text('Cannot reach backend server.')),
        );
      }
    }
  }

  Future<void> _logout() async {
    try {
      await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}/duty'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'isOnDuty': false}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {}
    await EditorSessionStorage.clearAll();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const EditorAuthScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final initials = widget.editorName.trim().isNotEmpty
        ? widget.editorName.trim().split(' ').map((e) => e.isNotEmpty ? e[0].toUpperCase() : '').take(2).join()
        : 'ED';

    final isOffline = _status == 'OFFLINE';
    final isBusy = _status == 'BUSY';
    final statusPillBg = isOffline
        ? Colors.white.withValues(alpha: 0.14)
        : (isBusy ? const Color(0xFFFEF3C7) : const Color(0xFFFFE4E6));
    final statusPillFg = isOffline
        ? Colors.white70
        : (isBusy ? const Color(0xFF92400E) : const Color(0xFF881337));
    final statusDotColor = isOffline
        ? Colors.white60
        : (isBusy ? const Color(0xFFFBBF24) : const Color(0xFFFB7185));

    final bodyContent = _isLoading
        ? const Center(child: CircularProgressIndicator(color: _accent))
        : RefreshIndicator(
            color: _accent,
            onRefresh: _loadProfile,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_error != null)
                        Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEE2E2),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: const Color(0xFFFCA5A5)),
                          ),
                          child: Text(_error!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                        ),

                      // 1. 3D Wine Burgundy Hero Partner Card
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF5B122F), Color(0xFF881337), Color(0xFFBE123C)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: const Color(0xFFFDA4AF).withValues(alpha: 0.25)),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF5B122F).withValues(alpha: 0.30),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.white.withValues(alpha: 0.18),
                                        border: Border.all(color: Colors.white.withValues(alpha: 0.55), width: 1.5),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black.withValues(alpha: 0.22),
                                            blurRadius: 10,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: CircleAvatar(
                                        radius: 28,
                                        backgroundColor: _cardBg,
                                        backgroundImage: _profilePhotoUrl != null ? NetworkImage(_profilePhotoUrl!) : null,
                                        child: _profilePhotoUrl == null
                                            ? Text(
                                                initials,
                                                style: const TextStyle(color: _accent, fontWeight: FontWeight.w900, fontSize: 20),
                                              )
                                            : null,
                                      ),
                                    ),
                                    Positioned(
                                      right: -1,
                                      bottom: -1,
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFFEF3C7),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: const Color(0xFF5B122F), width: 2),
                                        ),
                                        child: const Icon(Icons.verified_rounded, size: 12, color: Color(0xFFB45309)),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.editorName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 19,
                                          fontWeight: FontWeight.w900,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                      if (_email.isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          _email,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12),
                                        ),
                                      ],
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          _pill(_badge, const Color(0xFFFEF3C7), const Color(0xFF92400E)),
                                          if (_isCertified)
                                            _pill('CERTIFIED', const Color(0xFFECFDF5), const Color(0xFF065F46)),
                                          _pill(_status, statusPillBg, statusPillFg),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                InkWell(
                                  onTap: () => _toggleDuty(!_isOnDuty),
                                  borderRadius: BorderRadius.circular(16),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        SizedBox(
                                          height: 28,
                                          child: Transform.scale(
                                            scale: 0.85,
                                            child: Switch(
                                              value: _isOnDuty,
                                              activeThumbColor: _accent,
                                              activeTrackColor: const Color(0xFFFFE4E6),
                                              inactiveThumbColor: Colors.white70,
                                              inactiveTrackColor: Colors.white24,
                                              onChanged: _toggleDuty,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _isOnDuty ? 'ON DUTY' : 'OFFLINE',
                                          style: const TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                            letterSpacing: 0.5,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (_busyRate.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.18),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(color: statusDotColor, shape: BoxShape.circle),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _busyRate,
                                        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                                      ),
                                    ),
                                    const Icon(Icons.bolt_rounded, size: 15, color: Color(0xFFFDE68A)),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // 2. 3D Claymorphic 2x2 Partner Metrics Grid
                      Row(
                        children: [
                          Expanded(
                            child: _kpiTile3D(
                              icon: Icons.star_rounded,
                              iconBg: const Color(0xFFFEF3C7),
                              iconFg: const Color(0xFFB45309),
                              value: '$_rating ★',
                              label: 'Client Rating',
                              valueColor: const Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _kpiTile3D(
                              icon: Icons.reviews_rounded,
                              iconBg: const Color(0xFFFFE4E6),
                              iconFg: _accent,
                              value: '$_reviewCount',
                              label: 'Verified Reviews',
                              valueColor: _ink,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _kpiTile3D(
                              icon: Icons.video_library_rounded,
                              iconBg: const Color(0xFFFCE7F3),
                              iconFg: const Color(0xFF9D174D),
                              value: '$_completedOrders',
                              label: 'Edits Delivered',
                              valueColor: const Color(0xFF881337),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _kpiTile3D(
                              icon: Icons.verified_user_rounded,
                              iconBg: const Color(0xFFF3E8FF),
                              iconFg: const Color(0xFF7E22CE),
                              value: 'Studio Fixed',
                              label: 'Transparent Rate',
                              valueColor: _accent,
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // KYC & 5-Video Portfolio Shortcut
                      InkWell(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EditorKycScreen(
                                editorName: widget.editorName,
                                editorEmail: _email,
                              ),
                            ),
                          );
                          _loadProfile();
                          widget.onProfileUpdated?.call();
                        },
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: _cardBg,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: _border),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF881337).withValues(alpha: 0.06),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFFE4E6),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(Icons.verified_user_rounded, color: _accent, size: 22),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'KYC Docs & 5 Portfolio Videos',
                                      style: TextStyle(color: _ink, fontSize: 13.5, fontWeight: FontWeight.w900),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Status: $_kycStatus • $_portfolioCount/5 videos uploaded${_isCertified ? " • Certified" : ""}',
                                      style: const TextStyle(color: _muted, fontSize: 11.5),
                                    ),
                                  ],
                                ),
                              ),
                              const Icon(Icons.arrow_forward_ios_rounded, size: 15, color: _muted),
                            ],
                          ),
                        ),
                      ),

                      const SizedBox(height: 14),

                      // 3. 3D Expertise & Studio Gear Card
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: _cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: _border),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF881337).withValues(alpha: 0.06),
                              blurRadius: 14,
                              offset: const Offset(0, 5),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.all(7),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFE4E6),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Icon(Icons.auto_fix_high_rounded, size: 15, color: _accent),
                                    ),
                                    const SizedBox(width: 8),
                                    const Text(
                                      'EXPERTISE & STUDIO GEAR',
                                      style: TextStyle(color: _accent, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.8),
                                    ),
                                  ],
                                ),
                                InkWell(
                                  onTap: _openEditModal,
                                  borderRadius: BorderRadius.circular(12),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        colors: [Color(0xFF881337), Color(0xFFBE123C)],
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                      ),
                                      borderRadius: BorderRadius.circular(12),
                                      boxShadow: [
                                        BoxShadow(
                                          color: _accent.withValues(alpha: 0.22),
                                          blurRadius: 6,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.edit_rounded, size: 13, color: Colors.white),
                                        SizedBox(width: 5),
                                        Text('Edit Profile', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5)),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _specialty.trim().isEmpty ? 'Reels & Short-Form Editing' : _specialty,
                              style: const TextStyle(color: _ink, fontSize: 16, fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 10),
                            if (_tools.isNotEmpty)
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _tools
                                    .map((t) => Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                                          decoration: BoxDecoration(
                                            color: _innerBg,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: _border),
                                            boxShadow: [
                                              BoxShadow(
                                                color: const Color(0xFF881337).withValues(alpha: 0.04),
                                                blurRadius: 4,
                                                offset: const Offset(0, 2),
                                              ),
                                            ],
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Container(
                                                width: 6,
                                                height: 6,
                                                decoration: const BoxDecoration(color: _accent, shape: BoxShape.circle),
                                              ),
                                              const SizedBox(width: 6),
                                              Text(
                                                t,
                                                style: const TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.w700),
                                              ),
                                            ],
                                          ),
                                        ))
                                    .toList(),
                              ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                _metaBadge(Icons.translate_rounded, _languages, const Color(0xFFFEF3C7), const Color(0xFFB45309)),
                                _metaBadge(Icons.work_outline_rounded, _experience, const Color(0xFFFFE4E6), _accent),
                                _metaBadge(Icons.bolt_rounded, _speed, const Color(0xFFF3E8FF), const Color(0xFF7E22CE)),
                              ],
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // 4. Studio Menu Card
                      Container(
                        decoration: BoxDecoration(
                          color: _cardBg,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: _border),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF881337).withValues(alpha: 0.05),
                              blurRadius: 12,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            _menuTile(
                              icon: Icons.insights_rounded,
                              iconBg: const Color(0xFFFFE4E6),
                              iconFg: _accent,
                              title: 'Earnings & Insights',
                              subtitle: 'Monthly targets, speed & client ratings',
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => EditorAnalyticsScreen(editorName: widget.editorName)),
                                );
                              },
                            ),
                            const Divider(height: 1, indent: 68, endIndent: 16, color: _border),
                            _menuTile(
                              icon: Icons.workspace_premium_rounded,
                              iconBg: const Color(0xFFFEF3C7),
                              iconFg: const Color(0xFFB45309),
                              title: 'Partner Tier & Perks',
                              subtitle: 'Milestone rewards & badge benefits',
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => CreatorTierPerksScreen(
                                      editorName: widget.editorName,
                                      currentTier: _badge,
                                      rating: _rating,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // 5. Studio Partner Protection & SLA Card
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFFFF8F6), Color(0xFFFFFDF9)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: const Color(0xFFFECDD3)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.shield_rounded, size: 16, color: _accent),
                                SizedBox(width: 7),
                                Text(
                                  'STUDIO PARTNER PROTECTION',
                                  style: TextStyle(color: _accent, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.7),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            _slaRow(Icons.account_balance_wallet_rounded, 'Instant Escrow Credit', 'Payout unlocks immediately when client approves'),
                            const SizedBox(height: 8),
                            _slaRow(Icons.live_tv_rounded, 'Live Watch Party Sync', 'Collaborate frame-by-frame to cut revision time'),
                          ],
                        ),
                      ),

                      const SizedBox(height: 14),

                      // 6. Standalone Sign Out Pill Card
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: _logout,
                          borderRadius: BorderRadius.circular(18),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: const Color(0xFFFECACA)),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFFB91C1C).withValues(alpha: 0.05),
                                  blurRadius: 8,
                                  offset: const Offset(0, 3),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(9),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEE2E2),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(Icons.logout_rounded, color: Color(0xFFB91C1C), size: 20),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Sign Out',
                                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFFB91C1C)),
                                      ),
                                      Text(
                                        _email.isNotEmpty ? 'Signed in as $_email' : 'Switch partner account',
                                        style: const TextStyle(fontSize: 11.5, color: Color(0xFF991B1B)),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Icon(Icons.chevron_right_rounded, color: Color(0xFFB91C1C), size: 18),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );

    if (widget.embedded) {
      return bodyContent;
    }

    return Scaffold(
      backgroundColor: _canvasBg,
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
                    icon: const Icon(Icons.arrow_back_rounded, color: _cardBg),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Text(
                      'Partner Profile',
                      style: TextStyle(color: _cardBg, fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: _cardBg),
                    tooltip: 'Refresh',
                    onPressed: _loadProfile,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: bodyContent,
    );
  }

  Widget _menuTile({
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      leading: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: iconBg,
          borderRadius: BorderRadius.circular(13),
          boxShadow: [
            BoxShadow(
              color: iconFg.withValues(alpha: 0.14),
              blurRadius: 6,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Icon(icon, color: iconFg, size: 20),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: _ink)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 11.5, color: _muted)),
      trailing: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: _innerBg, borderRadius: BorderRadius.circular(10)),
        child: const Icon(Icons.chevron_right_rounded, color: _accent, size: 18),
      ),
      onTap: onTap,
    );
  }

  Widget _kpiTile3D({
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required String value,
    required String label,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF881337).withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: iconBg,
              borderRadius: BorderRadius.circular(13),
              boxShadow: [
                BoxShadow(
                  color: iconFg.withValues(alpha: 0.16),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(icon, color: iconFg, size: 18),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: valueColor, fontWeight: FontWeight.w900, fontSize: 15),
                ),
                const SizedBox(height: 1),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(8)),
      child: Text(text, style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
    );
  }

  Widget _metaBadge(IconData icon, String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: fg.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13.5, color: fg),
          const SizedBox(width: 5),
          Text(text, style: TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }

  Widget _slaRow(IconData icon, String title, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: const Color(0xFFFFE4E6),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 14, color: _accent),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: _ink, fontSize: 12.5, fontWeight: FontWeight.w800)),
              Text(desc, style: const TextStyle(color: _muted, fontSize: 11.5, fontWeight: FontWeight.w500)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _modalField(TextEditingController ctrl, String label, {TextInputType? keyboardType}) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      style: const TextStyle(color: _ink, fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _muted, fontSize: 12),
        filled: true,
        fillColor: _innerBg,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _border)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _border)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _accent, width: 1.5)),
      ),
    );
  }
}
