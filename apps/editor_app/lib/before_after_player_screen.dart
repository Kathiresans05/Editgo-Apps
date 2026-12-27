import 'package:flutter/material.dart';
import 'player/video_player_widget.dart';
import 'config/api_config.dart';

class BeforeAfterPlayerScreen extends StatefulWidget {
  final Map<String, dynamic> order;

  const BeforeAfterPlayerScreen({
    super.key,
    required this.order,
  });

  @override
  State<BeforeAfterPlayerScreen> createState() => _BeforeAfterPlayerScreenState();
}

class _BeforeAfterPlayerScreenState extends State<BeforeAfterPlayerScreen> {
  String _viewMode = 'TOGGLE'; // 'TOGGLE' (A/B Switch) or 'DUAL_VIEW' (Side-by-Side)
  bool _showEditedDraft = true;

  String _resolveStreamUrl(String raw) {
    final val = raw.trim();
    if (val.isEmpty) return '';
    if (val.startsWith('http')) {
      return val.replaceFirst('/api/media/download/', '/api/media/stream/');
    }
    if (val.startsWith('/')) {
      return '${ApiConfig.baseUrl}${val.replaceFirst('/api/media/download/', '/api/media/stream/')}';
    }
    return '${ApiConfig.baseUrl}/api/media/stream/$val';
  }

  @override
  Widget build(BuildContext context) {
    final orderNum = (widget.order['orderNumber'] ?? '').toString();
    final category = (widget.order['categoryName'] ?? 'Reel Edit').toString();
    final clientName = (widget.order['customerName'] ?? widget.order['clientName'] ?? 'Client').toString();
    final instructions = (widget.order['instructions'] ?? 'Follow client brief').toString();
    final revisionNotes = (widget.order['revisionNotes'] ?? '').toString().trim();
    final durSec = (widget.order['videoDurationSeconds'] is num) ? (widget.order['videoDurationSeconds'] as num).toInt() : 0;
    final status = (widget.order['status'] ?? '').toString();

    final rawUrl = _resolveStreamUrl((widget.order['mainVideoFilename'] ?? '').toString());
    final draftUrl = _resolveStreamUrl((widget.order['draftVideoUrl'] ?? '').toString());
    final activeToggleUrl = _showEditedDraft ? draftUrl : rawUrl;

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
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          'Raw vs Edited Compare â€¢ #$orderNum',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '$clientName â€¢ $category',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(
                      _viewMode == 'DUAL_VIEW' ? Icons.view_column_rounded : Icons.compare_arrows_rounded,
                      color: const Color(0xFFFFFDF9),
                      size: 21,
                    ),
                    tooltip: 'Switch Compare Mode',
                    onPressed: () {
                      setState(() {
                        _viewMode = _viewMode == 'TOGGLE' ? 'DUAL_VIEW' : 'TOGGLE';
                      });
                    },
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
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // 1. Mode Switcher
              Row(
                children: [
                  _buildModeTab('TOGGLE', 'A / B Switch'),
                  const SizedBox(width: 8),
                  _buildModeTab('DUAL_VIEW', 'Side-by-Side'),
                ],
              ),

              const SizedBox(height: 12),

              // 2. Real Video Player Comparison Area
              if (_viewMode == 'TOGGLE') ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFDF9),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE7DFD8)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _showEditedDraft = false),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: !_showEditedDraft ? const Color(0xFF5C4D52) : const Color(0xFFF6F1EC),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'BEFORE â€¢ Raw Clip',
                                  style: TextStyle(
                                    color: !_showEditedDraft ? Colors.white : const Color(0xFF5C4D52),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: GestureDetector(
                              onTap: () => setState(() => _showEditedDraft = true),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _showEditedDraft ? const Color(0xFF881337) : const Color(0xFFF6F1EC),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  'AFTER â€¢ Edited Draft',
                                  style: TextStyle(
                                    color: _showEditedDraft ? Colors.white : const Color(0xFF881337),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (activeToggleUrl.isNotEmpty)
                        LiveVideoPlayerWidget(
                          key: ValueKey('diff-$_showEditedDraft-$activeToggleUrl'),
                          videoUrl: activeToggleUrl,
                          height: 280,
                        )
                      else
                        _buildMissingVideoCard(
                          isAfter: _showEditedDraft,
                          height: 240,
                        ),
                    ],
                  ),
                ),
              ] else ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _buildDualSlot(
                        label: 'BEFORE â€¢ Raw',
                        videoUrl: rawUrl,
                        isAfter: false,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _buildDualSlot(
                        label: 'AFTER â€¢ Edited',
                        videoUrl: draftUrl,
                        isAfter: true,
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 14),

              // 3. Real Order & Review Details Card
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
                    const Text(
                      'ORDER COMPARISON DETAILS',
                      style: TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7),
                    ),
                    const SizedBox(height: 12),
                    _infoRow(Icons.movie_creation_outlined, 'Category & Length', '$category â€¢ ${durSec}s raw clip'),
                    const Divider(color: Color(0xFFF6F1EC), height: 16),
                    _infoRow(Icons.description_outlined, 'Client Brief', instructions),
                    if (revisionNotes.isNotEmpty) ...[
                      const Divider(color: Color(0xFFF6F1EC), height: 16),
                      _infoRow(Icons.rate_review_outlined, 'Latest Revision Notes', revisionNotes),
                    ],
                    const Divider(color: Color(0xFFF6F1EC), height: 16),
                    _infoRow(
                      Icons.verified_outlined,
                      'Draft Status',
                      draftUrl.isNotEmpty
                          ? 'Edited draft attached (${status.replaceAll('_', ' ')})'
                          : 'Waiting for edited draft upload',
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              SizedBox(
                width: double.infinity,
                height: 46,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 18),
                  label: const Text('Return to Orders Studio', style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.bold)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF881337),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    elevation: 0,
                  ),
                ),
              ),

              const SizedBox(height: 18),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeTab(String key, String label) {
    final active = _viewMode == key;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => _viewMode = key),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? const Color(0xFF881337) : const Color(0xFFFFFDF9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: active ? const Color(0xFF881337) : const Color(0xFFE7DFD8)),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active ? const Color(0xFFFFFDF9) : const Color(0xFF5C4D52),
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDualSlot({required String label, required String videoUrl, required bool isAfter}) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isAfter ? const Color(0xFFF3D5DC) : const Color(0xFFE7DFD8)),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 8),
            decoration: BoxDecoration(
              color: isAfter ? const Color(0xFFFFE4E6) : const Color(0xFFF6F1EC),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: isAfter ? const Color(0xFF881337) : const Color(0xFF5C4D52),
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (videoUrl.isNotEmpty)
            LiveVideoPlayerWidget(
              key: ValueKey('dual-$label-$videoUrl'),
              videoUrl: videoUrl,
              height: 220,
            )
          else
            _buildMissingVideoCard(isAfter: isAfter, height: 220),
        ],
      ),
    );
  }

  Widget _buildMissingVideoCard({required bool isAfter, required double height}) {
    return Container(
      width: double.infinity,
      height: height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFF6F1EC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE7DFD8)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(color: Color(0xFFFFE4E6), shape: BoxShape.circle),
            child: Icon(
              isAfter ? Icons.cloud_upload_outlined : Icons.videocam_off_outlined,
              color: const Color(0xFF9F1239),
              size: 28,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            isAfter ? 'Edited Draft Not Uploaded Yet' : 'No Raw Video Attached',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            isAfter
                ? 'Deliver your edited draft on this order to compare raw vs edited footage side-by-side.'
                : 'Client did not attach a raw clip file to this order.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String title, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: const Color(0xFF881337)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(color: Color(0xFF1F1619), fontSize: 12.5, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ],
    );
  }
}
