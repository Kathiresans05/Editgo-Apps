import 'package:flutter/material.dart';
import 'download/download_service.dart';
import 'download/download_types.dart';

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 MB';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String _formatSpeed(double bytesPerSec) {
  if (bytesPerSec <= 0) return 'Starting...';
  if (bytesPerSec < 1024 * 1024) {
    return '${(bytesPerSec / 1024).toStringAsFixed(0)} KB/s';
  }
  return '${(bytesPerSec / (1024 * 1024)).toStringAsFixed(1)} MB/s';
}

String _formatEta(int? etaSec) {
  if (etaSec == null) return 'Calculating time left...';
  if (etaSec <= 1) return '~1s left';
  if (etaSec < 60) return '~${etaSec}s left';
  final m = etaSec ~/ 60;
  final s = etaSec % 60;
  return '~${m}m ${s}s left';
}

String _displayFileName(String raw) {
  final name = raw.trim().split(RegExp(r'[/\\]')).last;
  final uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}(\.[a-zA-Z0-9]+)?$',
  );
  if (uuidRegex.hasMatch(name)) {
    final dot = name.lastIndexOf('.');
    final ext = dot != -1 ? name.substring(dot) : '.mp4';
    return 'Client_Footage$ext';
  }
  return name.isEmpty ? 'Client_Footage.mp4' : name;
}

class WebDownloadHelper {
  /// Universal downloader: works on Web (Desktop & Mobile Chrome) AND Native Mobile (Android / iOS)
  static Future<String?> downloadUrl(String url, String filename) {
    return DownloadService.downloadUrl(url, filename);
  }

  /// Universal downloader with live MB, %, speed & ETA modal
  static Future<bool> downloadWithUI(
    BuildContext context,
    String url,
    String filename, {
    String title = 'Downloading Footage',
  }) async {
    final res = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.6),
      builder: (_) => _EditorDownloadProgressDialog(
        url: url,
        filename: filename,
        title: title,
      ),
    );
    return res == true;
  }

  /// Universal text exporter: works on Web and Mobile
  static Future<String?> downloadTextFile(String content, String filename, {String mimeType = 'text/plain'}) {
    return DownloadService.downloadTextFile(content, filename, mimeType: mimeType);
  }
}

class _EditorDownloadProgressDialog extends StatefulWidget {
  final String url;
  final String filename;
  final String title;

  const _EditorDownloadProgressDialog({
    required this.url,
    required this.filename,
    required this.title,
  });

  @override
  State<_EditorDownloadProgressDialog> createState() => _EditorDownloadProgressDialogState();
}

class _EditorDownloadProgressDialogState extends State<_EditorDownloadProgressDialog> {
  DownloadProgressState _state = const DownloadProgressState();
  DownloadHandle _handle = DownloadHandle();

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _handle = DownloadHandle();
    setState(() => _state = const DownloadProgressState());
    DownloadService.downloadUrlStream(
      widget.url,
      widget.filename,
      handle: _handle,
      onProgress: (next) {
        if (mounted) setState(() => _state = next);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDone = _state.isDone;
    final hasError = _state.error != null;
    final isSaving = _state.isSaving;
    final fraction = _state.fraction;
    final pct = fraction != null ? (fraction * 100).round() : null;
    final displayName = _displayFileName(widget.filename);

    return Dialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 22),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDone
                          ? const Color(0xFFDCFCE7)
                          : (hasError ? const Color(0xFFFEE2E2) : const Color(0xFFFFF1F2)),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      isDone
                          ? Icons.check_circle_rounded
                          : (hasError ? Icons.error_outline_rounded : Icons.downloading_rounded),
                      color: isDone
                          ? const Color(0xFF16A34A)
                          : (hasError ? const Color(0xFFDC2626) : const Color(0xFFE11D48)),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isDone
                              ? 'Download Complete'
                              : (hasError ? 'Download Failed' : (isSaving ? 'Saving to Downloads...' : widget.title)),
                          style: const TextStyle(
                            color: Color(0xFF0F172A),
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF64748B),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (hasError)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Text(
                    _state.error!,
                    style: const TextStyle(color: Color(0xFF991B1B), fontSize: 12.5, height: 1.35),
                  ),
                )
              else if (isDone)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Saved Location',
                            style: TextStyle(color: Color(0xFF15803D), fontSize: 11, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            _formatBytes(_state.receivedBytes > 0 ? _state.receivedBytes : _state.totalBytes),
                            style: const TextStyle(color: Color(0xFF15803D), fontSize: 11.5, fontWeight: FontWeight.w900),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _state.savedPath ?? 'Downloads/EditGo/$displayName',
                        style: const TextStyle(color: Color(0xFF0F172A), fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                )
              else ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      pct != null ? '$pct%' : 'Downloading...',
                      style: const TextStyle(
                        color: Color(0xFFE11D48),
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      _state.totalBytes > 0
                          ? '${_formatBytes(_state.receivedBytes)} / ${_formatBytes(_state.totalBytes)}'
                          : '${_formatBytes(_state.receivedBytes)} downloaded',
                      style: const TextStyle(
                        color: Color(0xFF0F172A),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: isSaving ? 1.0 : fraction,
                    minHeight: 8,
                    backgroundColor: const Color(0xFFF1F5F9),
                    color: const Color(0xFFE11D48),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.speed_rounded, size: 14, color: Color(0xFF64748B)),
                          const SizedBox(width: 5),
                          Text(
                            _formatSpeed(_state.bytesPerSecond),
                            style: const TextStyle(color: Color(0xFF0F172A), fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Icon(Icons.schedule_rounded, size: 14, color: Color(0xFF64748B)),
                          const SizedBox(width: 4),
                          Text(
                            isSaving ? 'Finalizing...' : _formatEta(_state.etaSeconds),
                            style: const TextStyle(color: Color(0xFF64748B), fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                children: [
                  if (hasError) ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF0F172A),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Close', style: TextStyle(fontWeight: FontWeight.w700)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: _start,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFFE11D48),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ] else if (isDone) ...[
                    if (_state.contentUri != null && _state.contentUri!.isNotEmpty) ...[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => DownloadService.openDownloadedFile(_state.contentUri, widget.filename),
                          icon: const Icon(Icons.play_arrow_rounded, size: 17),
                          label: const Text('Open Video', style: TextStyle(fontWeight: FontWeight.w800)),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w900)),
                      ),
                    ),
                  ] else ...[
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          _handle.cancel?.call();
                          Navigator.pop(context, false);
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          side: const BorderSide(color: Color(0xFFFCA5A5)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Cancel Download', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
