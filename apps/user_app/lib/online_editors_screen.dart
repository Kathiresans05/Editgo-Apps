import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'player/video_player_widget.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class OnlineEditorsScreen extends StatefulWidget {
  final String categoryName;
  final Function(Map<String, dynamic>) onSelectEditor;
  final bool embeddedInTab;
  final String? expiredBannerText;
  final VoidCallback? onCancelOrder;
  final VoidCallback? onAutoMatchNext;

  const OnlineEditorsScreen({
    super.key,
    required this.categoryName,
    required this.onSelectEditor,
    this.embeddedInTab = false,
    this.expiredBannerText,
    this.onCancelOrder,
    this.onAutoMatchNext,
  });

  @override
  State<OnlineEditorsScreen> createState() => _OnlineEditorsScreenState();
}

class _OnlineEditorsScreenState extends State<OnlineEditorsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _notifiedEditors = {};
  String _selectedFilter = 'All';
  String _sortBy = 'Recommended';
  String _searchQuery = '';
  bool _isLoading = true;
  String? _errorMessage;
  List<Map<String, dynamic>> _editors = [];
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _fetchEditors();
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted) _fetchEditors(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchEditors({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _editors = data.map((e) {
              final m = Map<String, dynamic>.from(e);
              if (m['software'] is String) {
                m['software'] = (m['software'] as String)
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList();
              }
              return m;
            }).toList();
            _isLoading = false;
            _errorMessage = null;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _isLoading = false;
            _errorMessage = 'Backend returned status ${res.statusCode}. Unable to load live editors.';
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Cannot connect to backend (${ApiConfig.baseUrl}). Check internet & retry.';
        });
      }
    }
  }

  Future<List<Map<String, dynamic>>> _fetchEditorPortfolio(String editorName) async {
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/orders/editor/${Uri.encodeComponent(editorName)}'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        return data.map((e) => Map<String, dynamic>.from(e)).toList();
      }
    } catch (_) {}
    return [];
  }

  String _normalizedStatus(Map<String, dynamic> editor) {
    if (editor['isOnline'] == false) return 'OFFLINE';
    final s = (editor['status'] ?? 'ONLINE').toString().toUpperCase();
    if (s == 'OFFLINE') return 'OFFLINE';
    if (s == 'BUSY') return 'BUSY';
    return 'ONLINE';
  }

  int _statusRank(Map<String, dynamic> editor) {
    final s = _normalizedStatus(editor);
    if (s == 'ONLINE') return 0;
    if (s == 'BUSY') return 1;
    return 2;
  }

  int _extractMinutes(String text) {
    final match = RegExp(r'(\d+)').firstMatch(text);
    return match != null ? (int.tryParse(match.group(1)!) ?? 30) : 30;
  }

  List<String> _softwareList(Map<String, dynamic> editor) {
    final raw = editor['software'];
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return raw.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    }
    return ['Premiere Pro', 'CapCut'];
  }

  List<Map<String, dynamic>> _getFilteredAndSortedEditors() {
    final query = _searchQuery.trim().toLowerCase();
    final list = _editors.where((editor) {
      final status = _normalizedStatus(editor);

      if (_selectedFilter == 'Online Now' && status == 'OFFLINE') {
        return false;
      }
      if (_selectedFilter == 'Top Rated' && ((editor['rating'] ?? 0) as num) < 4.9) {
        return false;
      }
      if (_selectedFilter == 'Fast Delivery' &&
          _extractMinutes((editor['speed'] ?? '30').toString()) > 25) {
        return false;
      }
      if (_selectedFilter == 'Reels & Hooks') {
        final spec = (editor['specialty'] ?? '').toString().toLowerCase();
        final badge = (editor['badge'] ?? '').toString().toLowerCase();
        if (!spec.contains('reel') && !spec.contains('hook') && !badge.contains('reel')) {
          return false;
        }
      }
      if (query.isNotEmpty) {
        final name = (editor['name'] ?? '').toString().toLowerCase();
        final spec = (editor['specialty'] ?? '').toString().toLowerCase();
        final badge = (editor['badge'] ?? '').toString().toLowerCase();
        final langs = (editor['languages'] ?? '').toString().toLowerCase();
        final skills = _softwareList(editor).join(' ').toLowerCase();
        if (!name.contains(query) &&
            !spec.contains(query) &&
            !badge.contains(query) &&
            !langs.contains(query) &&
            !skills.contains(query)) {
          return false;
        }
      }
      return true;
    }).toList();

    list.sort((a, b) {
      // Always place OFFLINE editors at the bottom
      final aOff = _normalizedStatus(a) == 'OFFLINE' ? 1 : 0;
      final bOff = _normalizedStatus(b) == 'OFFLINE' ? 1 : 0;
      if (aOff != bOff) return aOff.compareTo(bOff);

      if (_sortBy == 'Highest Rated') {
        return ((b['rating'] ?? 0) as num).compareTo((a['rating'] ?? 0) as num);
      } else if (_sortBy == 'Fastest Delivery') {
        return _extractMinutes((a['speed'] ?? '').toString())
            .compareTo(_extractMinutes((b['speed'] ?? '').toString()));
      }

      // Recommended: ONLINE -> BUSY -> OFFLINE, then rating
      final rankCmp = _statusRank(a).compareTo(_statusRank(b));
      if (rankCmp != 0) return rankCmp;
      return ((b['rating'] ?? 0) as num).compareTo((a['rating'] ?? 0) as num);
    });

    return list;
  }

  void _toggleNotify(String name) {
    final already = _notifiedEditors.contains(name);
    setState(() {
      if (already) {
        _notifiedEditors.remove(name);
      } else {
        _notifiedEditors.add(name);
      }
    });
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          already
              ? 'Removed availability alert for $name'
              : "We'll notify you as soon as $name comes online!",
        ),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _selectEditorAndClose(Map<String, dynamic> editor) {
    final isBusy = _normalizedStatus(editor) == 'BUSY';
    final name = (editor['name'] ?? 'Editor').toString();
    if (isBusy) {
      final busyText = (editor['busyRate'] ?? 'Active edit in progress').toString();
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Joined priority queue for $name ($busyText)'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: const Color(0xFFB45309),
          duration: const Duration(seconds: 2),
        ),
      );
    }
    widget.onSelectEditor(editor);
    if (!widget.embeddedInTab) {
      Navigator.pop(context);
    }
  }

  void _openSortSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final options = [
          ('Recommended', 'Available editors first by rating', Icons.auto_awesome_rounded),
          ('Highest Rated', 'Top customer review scores first', Icons.star_rounded),
          ('Fastest Delivery', 'Shortest turnaround time first', Icons.bolt_rounded),
        ];
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Sort Editors By',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 10),
                ...options.map((opt) {
                  final isSelected = _sortBy == opt.$1;
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                    leading: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isSelected ? const Color(0xFFDBEAFE) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        opt.$3,
                        size: 20,
                        color: isSelected ? const Color(0xFF1E3A8A) : const Color(0xFF475569),
                      ),
                    ),
                    title: Text(
                      opt.$1,
                      style: TextStyle(
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                        fontSize: 14,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                    subtitle: Text(
                      opt.$2,
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
                    ),
                    trailing: isSelected
                        ? const Icon(Icons.check_circle_rounded, color: Color(0xFF1E3A8A))
                        : null,
                    onTap: () {
                      setState(() => _sortBy = opt.$1);
                      Navigator.pop(ctx);
                    },
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openSamplesSheet(Map<String, dynamic> editor) {
    final name = (editor['name'] ?? 'Editor').toString();
    final specialty = (editor['specialty'] ?? '').toString();
    final badge = (editor['badge'] ?? 'PRO').toString();
    final rating = (editor['rating'] ?? 4.8).toString();
    final completed = (editor['completedOrders'] ?? 120).toString();
    final exp = (editor['experience'] ?? '3 yrs exp').toString();
    final isCertified = editor['isCertified'] == true;
    final rawPhoto = (editor['profilePhotoUrl'] ?? editor['avatar'] ?? '').toString().trim();
    final photoUrl = rawPhoto.isEmpty ? null : (rawPhoto.startsWith('http') ? rawPhoto : '${ApiConfig.baseUrl}$rawPhoto');
    final List<String> portfolioVideos = (editor['portfolioVideoUrls'] is List)
        ? (editor['portfolioVideoUrls'] as List)
            .map((e) => (e ?? '').toString().trim())
            .where((e) => e.isNotEmpty)
            .map((e) => e.startsWith('http') ? e : '${ApiConfig.baseUrl}$e')
            .toList()
        : [];
    final sampleCount = (portfolioVideos.isNotEmpty ? portfolioVideos.length : (editor['sampleVideosCount'] ?? 0)).toString();
    final softwares = _softwareList(editor);
    final status = _normalizedStatus(editor);
    final isBusy = status == 'BUSY';
    final isOffline = status == 'OFFLINE';

    final portfolioFuture = _fetchEditorPortfolio(name);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: const Color(0xFFCBD5E1),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: isOffline ? const Color(0xFFE2E8F0) : const Color(0xFFDBEAFE),
                      backgroundImage: photoUrl != null ? NetworkImage(photoUrl) : null,
                      child: photoUrl == null
                          ? Text(
                              name.split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join(),
                              style: TextStyle(
                                color: isOffline ? const Color(0xFF475569) : const Color(0xFF1E40AF),
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            )
                          : null,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  name,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(Icons.verified_rounded, color: Color(0xFF2563EB), size: 16),
                              if (isCertified) ...[
                                const SizedBox(width: 4),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: const Text(
                                    'CERTIFIED',
                                    style: TextStyle(color: Color(0xFFB45309), fontSize: 9.5, fontWeight: FontWeight.w800),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          Text(
                            '$badge • $specialty',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6F8FA),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _buildMiniStat('Rating', '★ $rating'),
                      _buildMiniStat('Completed', '$completed+'),
                      _buildMiniStat('Experience', exp),
                      _buildMiniStat('Samples', '$sampleCount Clips'),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: softwares
                      .map(
                        (s) => Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            s,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 16),
                if (portfolioVideos.isNotEmpty) ...[
                  Text(
                    'KYC Verified Sample Portfolio (${portfolioVideos.length} Edits)',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 76,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: portfolioVideos.length,
                      itemBuilder: (_, idx) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: InkWell(
                          onTap: () {
                            showDialog(
                              context: ctx,
                              builder: (vCtx) => Dialog(
                                backgroundColor: const Color(0xFF14100E),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(maxWidth: 460),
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
                                        LiveVideoPlayerWidget(videoUrl: portfolioVideos[idx], height: 260),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            width: 118,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1E293B),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(Icons.play_circle_fill_rounded, color: Color(0xFF2563EB), size: 24),
                                const SizedBox(height: 4),
                                Text(
                                  'Sample #${idx + 1}',
                                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                const Text(
                  'Live Completed & Delivered Orders',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                ),
                const SizedBox(height: 8),
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: portfolioFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Center(child: CircularProgressIndicator(color: Color(0xFF1E3A8A), strokeWidth: 2.5)),
                      );
                    }
                    final allOrders = snapshot.data ?? [];
                    final delivered = allOrders
                        .where((o) => o['status'] == 'COMPLETED' || o['status'] == 'DRAFT_SUBMITTED')
                        .take(4)
                        .toList();
                    if (delivered.isEmpty) {
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF6F8FA),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          'No delivered orders recorded in database for $name yet.',
                          style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                        ),
                      );
                    }
                    return Column(
                      children: delivered.map((ord) {
                        final cat = (ord['categoryName'] ?? 'Reel Edit').toString();
                        final dur = (ord['videoDurationSeconds'] ?? 30).toString();
                        final ordNum = (ord['orderNumber'] ?? '').toString();
                        final feedback = (ord['reviewFeedback'] ?? ord['deliveryNotes'] ?? 'Delivered via EditGo Studio').toString();
                        final ordRating = ord['rating'];
                        final badgeLabel = ordRating != null ? '★ $ordRating Client Rated' : (ord['status'] ?? 'DONE').toString();
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF6F8FA),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDBEAFE),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(Icons.play_arrow_rounded, color: Color(0xFF1E3A8A), size: 24),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '$cat • ${dur}s (#$ordNum)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      feedback,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFDCFCE7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  badgeLabel,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF15803D),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: isOffline
                      ? OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _toggleNotify(name);
                          },
                          icon: Icon(
                            _notifiedEditors.contains(name)
                                ? Icons.notifications_active_rounded
                                : Icons.notifications_none_rounded,
                            size: 18,
                          ),
                          label: Text(
                            _notifiedEditors.contains(name)
                                ? 'Alert Active • Will Notify When Online'
                                : 'Notify Me When $name Comes Online',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF334155),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        )
                      : ElevatedButton.icon(
                          onPressed: () {
                            Navigator.pop(ctx);
                            _selectEditorAndClose(editor);
                          },
                          icon: Icon(
                            isBusy ? Icons.schedule_rounded : Icons.check_circle_outline_rounded,
                            size: 18,
                          ),
                          label: Text(
                            isBusy ? 'Join Queue for $name' : 'Select & Assign $name',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isBusy ? const Color(0xFFD97706) : const Color(0xFF1E3A8A),
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMiniStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
        ),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final filteredEditors = _getFilteredAndSortedEditors();
    final readyCount = _editors.where((e) => _normalizedStatus(e) == 'ONLINE').length;
    final busyCount = _editors.where((e) => _normalizedStatus(e) == 'BUSY').length;

    final subtitleText = busyCount > 0
        ? '$readyCount Ready • $busyCount In Work for ${widget.categoryName}'
        : '$readyCount Verified Editors Ready for ${widget.categoryName}';

    return Scaffold(
      backgroundColor: const Color(0xFFF6F8FA),
      body: Column(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF2563EB), Color(0xFF1E3A8A)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(24)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF1E3A8A).withValues(alpha: 0.26),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (!widget.embeddedInTab) ...[
                          IconButton(
                            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => Navigator.pop(context),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Online Editors Live',
                                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: -0.2),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.94),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: const BoxDecoration(color: Color(0xFF16A34A), shape: BoxShape.circle),
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        subtitleText,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFF15803D),
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                        ),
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
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: IconButton(
                            tooltip: 'Sort & Filter',
                            icon: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
                            onPressed: _openSortSheet,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, 3)),
                        ],
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.search_rounded, size: 20, color: Color(0xFF1E3A8A)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              onChanged: (val) => setState(() => _searchQuery = val),
                              style: const TextStyle(fontSize: 13.5, color: Color(0xFF0F172A)),
                              decoration: const InputDecoration(
                                hintText: 'Search by editor name, skill, or tool...',
                                hintStyle: TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                                border: InputBorder.none,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                          if (_searchQuery.isNotEmpty)
                            GestureDetector(
                              onTap: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                              child: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF64748B)),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (widget.expiredBannerText != null && widget.expiredBannerText!.trim().isNotEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
              decoration: const BoxDecoration(
                color: Color(0xFFFEF2F2),
                border: Border(bottom: BorderSide(color: Color(0xFFFCA5A5))),
              ),
              child: Row(
                children: [
                  const Icon(Icons.timer_off_rounded, color: Color(0xFFDC2626), size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.expiredBannerText!,
                      style: const TextStyle(
                        color: Color(0xFF991B1B),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (widget.onAutoMatchNext != null)
                    TextButton.icon(
                      onPressed: widget.onAutoMatchNext,
                      icon: const Icon(Icons.auto_awesome_rounded, size: 14, color: Color(0xFF1E3A8A)),
                      label: const Text(
                        'Auto-Match',
                        style: TextStyle(color: Color(0xFF1E3A8A), fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                      style: TextButton.styleFrom(
                        backgroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                          side: const BorderSide(color: Color(0xFF93C5FD)),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildFilterChip('All'),
                  _buildFilterChip('Online Now'),
                  _buildFilterChip('Top Rated'),
                  _buildFilterChip('Fast Delivery'),
                  _buildFilterChip('Reels & Hooks'),
                ],
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        CircularProgressIndicator(color: Color(0xFF1E3A8A)),
                        SizedBox(height: 12),
                        Text(
                          'Loading live editors from backend...',
                          style: TextStyle(color: Color(0xFF64748B), fontSize: 13),
                        ),
                      ],
                    ),
                  )
                : _errorMessage != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.cloud_off_rounded, size: 48, color: Color(0xFFEF4444)),
                              const SizedBox(height: 12),
                              const Text(
                                'Backend Connection Error',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _errorMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                onPressed: _fetchEditors,
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: const Text('Retry Connection'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF1E3A8A),
                                  foregroundColor: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                : filteredEditors.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.person_search_rounded, size: 48, color: Color(0xFF94A3B8)),
                              const SizedBox(height: 12),
                              Text(
                                _editors.isEmpty
                                    ? 'No live editors online right now'
                                    : 'No editors match your current filter',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _editors.isEmpty
                                    ? 'Real editors will appear here automatically once they sign in and go On Duty in the Editor App.'
                                    : 'Try clearing your search or switching back to All editors.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                              ),
                              const SizedBox(height: 16),
                              OutlinedButton.icon(
                                onPressed: () {
                                  if (_editors.isEmpty) {
                                    _fetchEditors();
                                  } else {
                                    _searchController.clear();
                                    setState(() {
                                      _selectedFilter = 'All';
                                      _searchQuery = '';
                                      _sortBy = 'Recommended';
                                    });
                                  }
                                },
                                icon: const Icon(Icons.refresh_rounded, size: 16),
                                label: Text(_editors.isEmpty ? 'Refresh Live List' : 'Reset Filters'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF1E3A8A),
                                  side: const BorderSide(color: Color(0xFF1E3A8A)),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        color: const Color(0xFF1E3A8A),
                        onRefresh: _fetchEditors,
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                          itemCount: filteredEditors.length,
                          separatorBuilder: (context, index) => const SizedBox(height: 14),
                          itemBuilder: (context, index) {
                            return _buildProEditorCard(filteredEditors[index]);
                          },
                        ),
                      ),
          ),
        ],
      ),
      bottomNavigationBar: (!widget.embeddedInTab && widget.onCancelOrder != null)
          ? Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
              ),
              child: SafeArea(
                child: OutlinedButton.icon(
                  onPressed: widget.onCancelOrder,
                  icon: const Icon(Icons.cancel_outlined, size: 17, color: Color(0xFFDC2626)),
                  label: const Text(
                    'Cancel Order & Return Home',
                    style: TextStyle(color: Color(0xFFDC2626), fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
            )
          : null,
    );
  }

  Widget _buildFilterChip(String label) {
    final isSelected = _selectedFilter == label;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: isSelected,
        showCheckmark: isSelected,
        checkmarkColor: const Color(0xFF1E3A8A),
        selectedColor: const Color(0xFFDBEAFE),
        backgroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        side: BorderSide(
          color: isSelected ? const Color(0xFF1E3A8A) : const Color(0xFFCBD5E1),
        ),
        labelStyle: TextStyle(
          color: isSelected ? const Color(0xFF1E3A8A) : const Color(0xFF334155),
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        ),
        onSelected: (_) => setState(() => _selectedFilter = label),
      ),
    );
  }

  (Color bg, Color fg) _badgeColors(String badge, {bool isOffline = false}) {
    if (isOffline) {
      return (const Color(0xFFE2E8F0), const Color(0xFF475569));
    }
    final upper = badge.toUpperCase();
    if (upper.contains('TOP') || upper.contains('ELITE') || upper.contains('CERTIFIED')) {
      return (const Color(0xFFFEF3C7), const Color(0xFFB45309));
    }
    if (upper.contains('MOTION') || upper.contains('WIZARD')) {
      return (const Color(0xFFD1FAE5), const Color(0xFF065F46));
    }
    return (const Color(0xFFDBEAFE), const Color(0xFF1E40AF));
  }

  Widget _buildProEditorCard(Map<String, dynamic> editor) {
    final status = _normalizedStatus(editor);
    final isBusy = status == 'BUSY';
    final isOffline = status == 'OFFLINE';
    final name = (editor['name'] ?? 'Editor').toString();
    final initials = name.split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join();
    final softwares = _softwareList(editor);
    final badge = (editor['badge'] ?? 'PRO').toString();
    final isCertified = editor['isCertified'] == true;
    final rawPhoto = (editor['profilePhotoUrl'] ?? editor['avatar'] ?? '').toString().trim();
    final photoUrl = rawPhoto.isEmpty ? null : (rawPhoto.startsWith('http') ? rawPhoto : '${ApiConfig.baseUrl}$rawPhoto');
    final (badgeBg, badgeFg) = _badgeColors(badge, isOffline: isOffline);
    final portfolioCount = (editor['portfolioVideoUrls'] is List) ? (editor['portfolioVideoUrls'] as List).length : null;
    final sampleCount = portfolioCount ?? editor['sampleVideosCount'];
    final completedOrders = editor['completedOrders'];
    final isNotified = _notifiedEditors.contains(name);

    final statusDotColor = isOffline
        ? const Color(0xFF94A3B8)
        : (isBusy ? const Color(0xFFF59E0B) : const Color(0xFF16A34A));
    final statusBgColor = isOffline
        ? const Color(0xFFE2E8F0)
        : (isBusy ? const Color(0xFFFEF3C7) : const Color(0xFFDCFCE7));
    final statusTextColor = isOffline
        ? const Color(0xFF475569)
        : (isBusy ? const Color(0xFF92400E) : const Color(0xFF166534));
    final defaultStatusLabel = isOffline
        ? 'Currently offline • Back soon'
        : (isBusy ? 'In active edit • ~10m wait' : 'Ready to start immediately');
    final statusText = (editor['busyRate'] ?? defaultStatusLabel).toString();

    return Container(
      decoration: BoxDecoration(
        color: isOffline ? const Color(0xFFFAFAFB) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isBusy
              ? const Color(0xFFFDE68A)
              : (isOffline ? const Color(0xFFE2E8F0) : const Color(0xFFE2E8F0)),
        ),
        boxShadow: isOffline
            ? []
            : [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Opacity(
            opacity: isOffline ? 0.68 : 1.0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Avatar + Status Indicator + Rating
                  Column(
                    children: [
                      Stack(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(2),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isOffline
                                    ? const Color(0xFFCBD5E1)
                                    : (isBusy ? const Color(0xFFFCD34D) : const Color(0xFFBFDBFE)),
                                width: 1.5,
                              ),
                            ),
                            child: CircleAvatar(
                              radius: 30,
                              backgroundColor: isOffline
                                  ? const Color(0xFFE2E8F0)
                                  : (isBusy ? const Color(0xFFFEF3C7) : const Color(0xFFEFF6FF)),
                              backgroundImage: photoUrl != null ? NetworkImage(photoUrl) : null,
                              child: photoUrl == null
                                  ? Text(
                                      initials,
                                      style: TextStyle(
                                        color: isOffline
                                            ? const Color(0xFF64748B)
                                            : (isBusy ? const Color(0xFFB45309) : const Color(0xFF1E40AF)),
                                        fontWeight: FontWeight.bold,
                                        fontSize: 20,
                                      ),
                                    )
                                  : null,
                            ),
                          ),
                          Positioned(
                            bottom: 2,
                            right: 2,
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: statusDotColor,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2.5),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded, size: 13, color: Color(0xFFD97706)),
                            const SizedBox(width: 2),
                            Text(
                              (editor['rating'] ?? 4.8).toString(),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11.5,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '(${editor['reviewCount'] ?? 100} reviews)',
                        style: const TextStyle(fontSize: 10, color: Color(0xFF64748B)),
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  // Editor Bio & Skills
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              name,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                              decoration: BoxDecoration(
                                color: badgeBg,
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                badge,
                                style: TextStyle(
                                  color: badgeFg,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.3,
                                ),
                              ),
                            ),
                            if (isCertified)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: const Color(0xFFFCD34D)),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.workspace_premium_rounded, color: Color(0xFFB45309), size: 11),
                                    SizedBox(width: 2),
                                    Text(
                                      'CERTIFIED',
                                      style: TextStyle(color: Color(0xFFB45309), fontSize: 9, fontWeight: FontWeight.w800),
                                    ),
                                  ],
                                ),
                              ),
                            if (isBusy)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: const Color(0xFFFCD34D)),
                                ),
                                child: const Text(
                                  'LIVE EDITING',
                                  style: TextStyle(
                                    color: Color(0xFF92400E),
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              )
                            else if (isOffline)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: const Text(
                                  'OFFLINE',
                                  style: TextStyle(
                                    color: Color(0xFF475569),
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          (editor['specialty'] ?? '').toString(),
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF334155),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 5,
                          children: softwares
                              .map(
                                (tool) => Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFE2E8F0)),
                                  ),
                                  child: Text(
                                    tool,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          children: [
                            _buildMetaItem(
                              Icons.translate_rounded,
                              (editor['languages'] ?? 'Tamil, English').toString(),
                            ),
                            _buildMetaItem(
                              Icons.work_outline_rounded,
                              (editor['experience'] ?? '3 yrs exp').toString(),
                            ),
                            if (completedOrders != null)
                              _buildMetaItem(
                                Icons.verified_outlined,
                                '$completedOrders+ edits',
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              Icons.bolt_rounded,
                              size: 15,
                              color: isOffline ? const Color(0xFF64748B) : const Color(0xFF1E3A8A),
                            ),
                            const SizedBox(width: 3),
                            Flexible(
                              child: Text(
                                (editor['speed'] ?? '20 mins delivery').toString(),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isOffline ? const Color(0xFF64748B) : const Color(0xFF1E40AF),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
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
          // Status & Rate Strip + Dedicated Action Buttons (Zero Overflow!)
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            decoration: BoxDecoration(
              color: isOffline ? const Color(0xFFF1F5F9) : const Color(0xFFF6F8FA),
              borderRadius: const BorderRadius.vertical(bottom: Radius.circular(16)),
              border: const Border(top: BorderSide(color: Color(0xFFE2E8F0))),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: statusBgColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: statusDotColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Flexible(
                                child: Text(
                                  statusText,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: statusTextColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Text(
                      'Studio Rate',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: OutlinedButton.icon(
                        onPressed: () => _openSamplesSheet(editor),
                        icon: const Icon(Icons.play_circle_outline_rounded, size: 16, color: Color(0xFF334155)),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            sampleCount != null ? 'Samples ($sampleCount)' : 'Samples',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1E293B),
                            ),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: isOffline
                          ? OutlinedButton.icon(
                              onPressed: () => _toggleNotify(name),
                              icon: Icon(
                                isNotified
                                    ? Icons.notifications_active_rounded
                                    : Icons.notifications_none_rounded,
                                size: 16,
                                color: isNotified ? const Color(0xFF0F172A) : const Color(0xFF475569),
                              ),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isNotified ? 'Alert Set ✓' : 'Notify Me',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: isNotified ? const Color(0xFF0F172A) : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                backgroundColor: isNotified ? const Color(0xFFE2E8F0) : Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                side: BorderSide(
                                  color: isNotified ? const Color(0xFF94A3B8) : const Color(0xFFCBD5E1),
                                ),
                              ),
                            )
                          : ElevatedButton.icon(
                              onPressed: () => _selectEditorAndClose(editor),
                              icon: Icon(
                                isBusy ? Icons.schedule_rounded : Icons.check_circle_outline_rounded,
                                size: 16,
                              ),
                              label: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  isBusy ? 'Join Queue' : 'Select & Assign',
                                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: isBusy ? const Color(0xFFD97706) : const Color(0xFF1E3A8A),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetaItem(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12.5, color: const Color(0xFF64748B)),
        const SizedBox(width: 4),
        Text(
          text,
          style: const TextStyle(fontSize: 11.5, color: Color(0xFF475569), fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}
