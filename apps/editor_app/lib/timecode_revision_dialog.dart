import 'dart:convert';
import 'package:flutter/material.dart';
import 'player/video_player_controller.dart';
import 'player/video_player_widget.dart';
import 'upload/web_upload_helper.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class RevisionTaskItem {
  final String? voiceNoteId;
  final String timestamp;
  final int seconds;
  final String instruction;
  final String sourceLabel;
  bool isCompleted;

  RevisionTaskItem({
    this.voiceNoteId,
    required this.timestamp,
    required this.seconds,
    required this.instruction,
    required this.sourceLabel,
    this.isCompleted = false,
  });
}

class TimecodeRevisionDialog extends StatefulWidget {
  final Map<String, dynamic> order;
  final VoidCallback onSubmitted;

  const TimecodeRevisionDialog({
    super.key,
    required this.order,
    required this.onSubmitted,
  });

  @override
  State<TimecodeRevisionDialog> createState() => _TimecodeRevisionDialogState();
}

class _TimecodeRevisionDialogState extends State<TimecodeRevisionDialog> {
  static const _cardBg = Color(0xFFFFFDF9);
  static const _canvasBg = Color(0xFFF6F1EC);
  static const _border = Color(0xFFE7DFD8);
  static const _ink = Color(0xFF1F1619);
  static const _muted = Color(0xFF5C4D52);
  static const _accent = Color(0xFF881337);

  late Map<String, dynamic> _order;
  List<RevisionTaskItem> _tasks = [];
  int _activeScrubSeconds = 0;
  int _totalDurationSeconds = 30;
  bool _isLoading = true;
  bool _isUploadingV2 = false;
  bool _isSubmitting = false;

  late final LiveVideoController _videoController;
  final TextEditingController _v2UrlController = TextEditingController();
  final TextEditingController _v2NotesController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _order = Map<String, dynamic>.from(widget.order);
    final rawDur = _order['videoDurationSeconds'];
    if (rawDur is num && rawDur.toInt() > 0) {
      _totalDurationSeconds = rawDur.toInt();
    }

    _videoController = LiveVideoController(
      onDurationKnown: (dur) {
        if (mounted && dur > 0) {
          setState(() {
            _totalDurationSeconds = dur;
            if (_activeScrubSeconds > dur) _activeScrubSeconds = dur;
          });
        }
      },
      onTimeChanged: (sec) {
        if (mounted) {
          setState(() => _activeScrubSeconds = sec.clamp(0, _totalDurationSeconds));
        }
      },
    );

    _loadLiveRevisions();
  }

  @override
  void dispose() {
    _videoController.detach();
    _v2UrlController.dispose();
    _v2NotesController.dispose();
    super.dispose();
  }

  Future<void> _loadLiveRevisions() async {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    if (orderNum.isEmpty) {
      if (mounted) setState(() => _isLoading = false);
      return;
    }

    try {
      final results = await Future.wait([
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum')).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room')).timeout(const Duration(seconds: 30)),
        AuthHttp.get(Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/messages')).timeout(const Duration(seconds: 30)),
      ]);

      if (results[0].statusCode == 200) {
        _order = Map<String, dynamic>.from(jsonDecode(results[0].body));
        final dur = _order['videoDurationSeconds'];
        if (dur is num && dur.toInt() > 0) {
          _totalDurationSeconds = dur.toInt();
        }
      }

      final List<RevisionTaskItem> liveItems = [];

      // 1. Real Watch Party pinned voice notes (with persisted resolved status)
      if (results[1].statusCode == 200) {
        final room = jsonDecode(results[1].body);
        final vns = (room['voiceNotes'] as List?) ?? [];
        for (final rawVn in vns) {
          final vn = Map<String, dynamic>.from(rawVn);
          final sec = (vn['timestampSecond'] is num) ? (vn['timestampSecond'] as num).toInt() : 0;
          final ts = (vn['timecodeFormatted'] ?? _formatSec(sec)).toString();
          final text = (vn['transcription'] ?? 'Pinned audio note').toString();
          final resolved = vn['isResolved'] == true || vn['resolved'] == true;
          liveItems.add(
            RevisionTaskItem(
              voiceNoteId: vn['id']?.toString(),
              timestamp: ts,
              seconds: sec,
              instruction: text,
              sourceLabel: 'Watch Party Note',
              isCompleted: resolved,
            ),
          );
        }
      }

      // 2. Real Revision Request notes stored on Order entity
      final rawRevNotes = (_order['revisionNotes'] ?? '').toString().trim();
      if (rawRevNotes.isNotEmpty) {
        final match = RegExp(r'\[?(\d{1,2}:\d{2})\]?').firstMatch(rawRevNotes);
        final ts = match != null ? _normalizeTs(match.group(1)!) : '00:00';
        final sec = _parseSeconds(ts);
        final cleanInstruction = match != null
            ? rawRevNotes.replaceFirst(match.group(0)!, '').replaceFirst(RegExp(r'^[\s\-:]+'), '').trim()
            : rawRevNotes;
        liveItems.add(
          RevisionTaskItem(
            timestamp: ts,
            seconds: sec,
            instruction: cleanInstruction.isNotEmpty ? cleanInstruction : rawRevNotes,
            sourceLabel: 'Client Revision',
          ),
        );
      }

      // 3. Real chat messages marked as Revision Requested
      if (results[2].statusCode == 200) {
        final List<dynamic> msgs = jsonDecode(results[2].body);
        for (final rawMsg in msgs) {
          final text = (rawMsg['messageText'] ?? '').toString().trim();
          if (text.startsWith('Revision Requested at ')) {
            final match = RegExp(r'(\d{1,2}:\d{2})').firstMatch(text);
            final ts = match != null ? _normalizeTs(match.group(1)!) : '00:00';
            final sec = _parseSeconds(ts);
            final cleaned = text.replaceFirst(RegExp(r'^Revision Requested at \d{1,2}:\d{2}:\s*'), '').trim();
            final alreadyAdded = liveItems.any((t) => t.instruction == cleaned && t.timestamp == ts);
            if (!alreadyAdded && cleaned.isNotEmpty) {
              liveItems.add(
                RevisionTaskItem(
                  timestamp: ts,
                  seconds: sec,
                  instruction: cleaned,
                  sourceLabel: 'Chat Request',
                ),
              );
            }
          }
        }
      }

      if (mounted) {
        setState(() {
          _tasks = liveItems;
          if (_tasks.isNotEmpty) {
            _activeScrubSeconds = _tasks.first.seconds.clamp(0, _totalDurationSeconds);
          }
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _normalizeTs(String raw) {
    final parts = raw.split(':');
    if (parts.length == 2) {
      final m = int.tryParse(parts[0]) ?? 0;
      final s = int.tryParse(parts[1]) ?? 0;
      return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '00:00';
  }

  String _formatSec(int sec) {
    final m = (sec ~/ 60).toString().padLeft(2, '0');
    final s = (sec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  int _parseSeconds(String ts) {
    try {
      final parts = ts.split(':');
      if (parts.length == 2) {
        return int.parse(parts[0]) * 60 + int.parse(parts[1]);
      }
    } catch (_) {}
    return 0;
  }

  String get _activeVideoStreamUrl {
    final draft = (_order['draftVideoUrl'] ?? '').toString().trim();
    final mainFile = (_order['mainVideoFilename'] ?? '').toString().trim();
    final source = draft.isNotEmpty ? draft : mainFile;
    if (source.isEmpty) return '';
    if (source.startsWith('http')) {
      return source.replaceFirst('/api/media/download/', '/api/media/stream/');
    }
    if (source.startsWith('/api/media/')) {
      return '${ApiConfig.baseUrl}${source.replaceFirst('/api/media/download/', '/api/media/stream/')}';
    }
    return '${ApiConfig.baseUrl}/api/media/stream/$source';
  }

  int get _completedCount => _tasks.where((t) => t.isCompleted).length;
  double get _progressPercent => _tasks.isEmpty ? 0.0 : _completedCount / _tasks.length;

  Future<void> _toggleTask(RevisionTaskItem task, bool checked) async {
    setState(() => task.isCompleted = checked);
    if (task.voiceNoteId != null) {
      final orderNum = (_order['orderNumber'] ?? '').toString();
      try {
        await AuthHttp.put(
          Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/sync-room/voice-notes/${task.voiceNoteId}/resolve'),
        );
      } catch (_) {}
    }
  }

  Future<void> _submitV2Draft() async {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    if (orderNum.isEmpty) return;

    if (_v2UrlController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(backgroundColor: Colors.redAccent, content: Text('Please upload your v2 video or paste a stream URL first.')),
      );
      return;
    }

    if (_tasks.isNotEmpty && _completedCount < _tasks.length) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: _cardBg,
          title: const Text('Unchecked Revision Items', style: TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.bold)),
          content: Text(
            'You have checked $_completedCount of ${_tasks.length} requested revisions. Submit updated draft anyway?',
            style: const TextStyle(color: _muted, fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel', style: TextStyle(color: _muted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(backgroundColor: _accent, foregroundColor: Colors.white),
              child: const Text('Submit Anyway'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _isSubmitting = true);
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders/$orderNum/deliver'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'draftVideoUrl': _v2UrlController.text.trim(),
          'deliveryNotes': _v2NotesController.text.trim().isNotEmpty
              ? _v2NotesController.text.trim()
              : 'Updated revision draft delivered.',
        }),
      );

      if (res.statusCode == 200) {
        if (mounted) {
          Navigator.pop(context);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: const Color(0xFF881337),
              content: Text('Updated draft for #$orderNum delivered to client!'),
            ),
          );
          widget.onSubmitted();
        }
      } else {
        if (mounted) {
          setState(() => _isSubmitting = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              backgroundColor: Colors.redAccent,
              content: Text('Failed to submit draft (HTTP ${res.statusCode}).'),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text('Error: $e')),
        );
      }
    }
  }

  void _scrubToSecond(int sec) {
    final clamped = sec.clamp(0, _totalDurationSeconds);
    setState(() => _activeScrubSeconds = clamped);
    _videoController.seekTo(clamped);
  }

  @override
  Widget build(BuildContext context) {
    final orderNum = (_order['orderNumber'] ?? '').toString();
    final clientName = (_order['customerName'] ?? 'Client').toString();
    final category = (_order['categoryName'] ?? 'Video Reel').toString();
    final revCount = (_order['revisionCount'] is num) ? (_order['revisionCount'] as num).toInt() : 0;
    final videoUrl = _activeVideoStreamUrl;

    return Container(
      height: MediaQuery.of(context).size.height * 0.90,
      decoration: const BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            decoration: const BoxDecoration(
              color: _canvasBg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(bottom: BorderSide(color: _border)),
            ),
            child: Column(
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(color: _border, borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFEDD5),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Icon(Icons.rate_review_rounded, color: _accent, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Revision Hub: #$orderNum',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: _ink, fontSize: 15, fontWeight: FontWeight.bold),
                                ),
                                Text(
                                  '$clientName • $category • Round $revCount',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: _muted, fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, color: _accent, size: 20),
                      tooltip: 'Refresh Live Revisions',
                      onPressed: () {
                        setState(() => _isLoading = true);
                        _loadLiveRevisions();
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: _muted, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
          ),

          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: _accent))
                : ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (videoUrl.isNotEmpty) ...[
                        LiveVideoPlayerWidget(
                          key: ValueKey('rev-$videoUrl'),
                          videoUrl: videoUrl,
                          height: 195,
                          controller: _videoController,
                        ),
                        const SizedBox(height: 12),
                      ],

                      // 1. Live Interactive Timeline Scrub Bar
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.av_timer_rounded, color: _accent, size: 16),
                                    SizedBox(width: 6),
                                    Text('Interactive Timeline Scrub', style: TextStyle(color: _ink, fontSize: 12, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(color: const Color(0xFFFFEDD5), borderRadius: BorderRadius.circular(4)),
                                  child: Text(
                                    'Scrubbed: ${_formatSec(_activeScrubSeconds)} / ${_formatSec(_totalDurationSeconds)}',
                                    style: const TextStyle(color: Color(0xFFC2410C), fontSize: 10, fontWeight: FontWeight.bold),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SliderTheme(
                              data: SliderTheme.of(context).copyWith(
                                activeTrackColor: _accent,
                                inactiveTrackColor: _border,
                                thumbColor: _accent,
                                trackHeight: 4,
                                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                                overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                              ),
                              child: Slider(
                                value: _activeScrubSeconds.toDouble().clamp(0, _totalDurationSeconds.toDouble()),
                                min: 0,
                                max: _totalDurationSeconds.toDouble(),
                                onChanged: (val) => _scrubToSecond(val.toInt()),
                              ),
                            ),
                            if (_tasks.isNotEmpty)
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: _tasks.map((task) {
                                  final isSelected = _activeScrubSeconds == task.seconds;
                                  return GestureDetector(
                                    onTap: () => _scrubToSecond(task.seconds),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                      decoration: BoxDecoration(
                                        color: isSelected ? _accent : _canvasBg,
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: isSelected ? _accent : (task.isCompleted ? const Color(0xFF881337) : _border),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            task.isCompleted ? Icons.check_circle : Icons.location_on,
                                            size: 11,
                                            color: isSelected ? Colors.white : (task.isCompleted ? const Color(0xFF9F1239) : _accent),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            task.timestamp,
                                            style: TextStyle(
                                              color: isSelected ? Colors.white : _ink,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 16),

                      // 2. Live Revision Checklist
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('LIVE REVISION CHECKLIST', style: TextStyle(color: _muted, fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8)),
                          Text(
                            _tasks.isEmpty
                                ? '0 Live Requests'
                                : '$_completedCount of ${_tasks.length} Resolved (${(_progressPercent * 100).toInt()}%)',
                            style: TextStyle(
                              color: _tasks.isNotEmpty && _completedCount == _tasks.length ? const Color(0xFF881337) : _accent,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: _progressPercent,
                          backgroundColor: _border,
                          valueColor: AlwaysStoppedAnimation<Color>(_completedCount == _tasks.length && _tasks.isNotEmpty ? const Color(0xFF881337) : _accent),
                          minHeight: 5,
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (_tasks.isEmpty)
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: _border),
                          ),
                          child: const Row(
                            children: [
                              Icon(Icons.check_circle_outline_rounded, color: Color(0xFF9F1239), size: 22),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'No revision requests or Watch Party pins from client yet. When client requests changes or pins voice notes, they appear here live.',
                                  style: TextStyle(color: _muted, fontSize: 12, height: 1.35),
                                ),
                              ),
                            ],
                          ),
                        )
                      else
                        ..._tasks.map((task) {
                          final isActive = _activeScrubSeconds == task.seconds;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: isActive ? const Color(0xFFFFE4E6).withValues(alpha: 0.45) : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isActive ? _accent : (task.isCompleted ? const Color(0xFF881337).withValues(alpha: 0.4) : _border),
                              ),
                            ),
                            child: CheckboxListTile(
                              value: task.isCompleted,
                              activeColor: const Color(0xFF881337),
                              checkColor: Colors.white,
                              onChanged: (val) => _toggleTask(task, val ?? false),
                              title: Row(
                                children: [
                                  GestureDetector(
                                    onTap: () => _scrubToSecond(task.seconds),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFE4E6),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        task.timestamp,
                                        style: const TextStyle(color: Color(0xFF881337), fontSize: 11, fontWeight: FontWeight.bold, fontFamily: 'monospace'),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      task.instruction,
                                      style: TextStyle(
                                        color: task.isCompleted ? _muted : _ink,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        decoration: task.isCompleted ? TextDecoration.lineThrough : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  task.sourceLabel,
                                  style: const TextStyle(color: _muted, fontSize: 10.5),
                                ),
                              ),
                            ),
                          );
                        }),

                      const SizedBox(height: 16),

                      // 3. Submit Version 2+ Updated Render Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.cloud_upload_rounded, color: _accent, size: 18),
                                const SizedBox(width: 8),
                                Text('Submit Version ${revCount + 1} Render', style: const TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.bold)),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _v2UrlController,
                                    style: const TextStyle(color: _ink, fontSize: 12),
                                    decoration: InputDecoration(
                                      labelText: 'Updated Draft Video (.mp4 / Stream URL)',
                                      labelStyle: const TextStyle(color: _muted, fontSize: 11),
                                      hintText: 'Upload revised .mp4 or paste URL...',
                                      hintStyle: const TextStyle(color: Color(0xFF9C8B7E), fontSize: 11.5),
                                      prefixIcon: const Icon(Icons.link, color: _accent, size: 16),
                                      filled: true,
                                      fillColor: _canvasBg,
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _border)),
                                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _border)),
                                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _accent)),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: _isUploadingV2
                                      ? null
                                      : () async {
                                          final messenger = ScaffoldMessenger.of(context);
                                          setState(() => _isUploadingV2 = true);
                                          final uploaded = await WebUploadHelper.pickAndUploadVideo();
                                          if (mounted) setState(() => _isUploadingV2 = false);
                                          if (uploaded != null) {
                                            final stored = (uploaded['storedName'] ?? '').toString();
                                            if (stored.isNotEmpty) {
                                              _v2UrlController.text = '${ApiConfig.baseUrl}/api/media/stream/$stored';
                                              messenger.showSnackBar(
                                                SnackBar(backgroundColor: const Color(0xFF881337), content: Text('Revised video uploaded: ${uploaded['originalName'] ?? stored}')),
                                              );
                                            }
                                          }
                                        },
                                  icon: _isUploadingV2
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                      : const Icon(Icons.upload_file_rounded, size: 15, color: Colors.white),
                                  label: const Text('Upload', style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _accent,
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _v2NotesController,
                              maxLines: 2,
                              style: const TextStyle(color: _ink, fontSize: 12),
                              decoration: InputDecoration(
                                labelText: 'Changelog / Delivery Notes for Client',
                                labelStyle: const TextStyle(color: _muted, fontSize: 11),
                                hintText: 'Describe the revision changes completed...',
                                hintStyle: const TextStyle(color: Color(0xFF9C8B7E), fontSize: 11.5),
                                prefixIcon: const Icon(Icons.edit_note_rounded, color: _accent, size: 16),
                                filled: true,
                                fillColor: _canvasBg,
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _border)),
                                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _border)),
                                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: _accent)),
                              ),
                            ),
                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              height: 44,
                              child: ElevatedButton.icon(
                                onPressed: _isSubmitting ? null : _submitV2Draft,
                                icon: _isSubmitting
                                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                                    : const Icon(Icons.send_rounded, color: Colors.white, size: 18),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _accent,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                  elevation: 0,
                                ),
                                label: Text(
                                  _isSubmitting ? 'Delivering...' : 'Deliver Revised Draft to Client',
                                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
