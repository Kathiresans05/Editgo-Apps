import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../config/api_config.dart';

Widget buildAdminVideoPlayer({required String videoUrl, double height = 240}) {
  return _AdminNativeVideoBox(
    key: ValueKey('adm-io-vid-$videoUrl'),
    videoUrl: videoUrl,
    height: height,
  );
}

class _AdminNativeVideoBox extends StatefulWidget {
  final String videoUrl;
  final double height;

  const _AdminNativeVideoBox({
    super.key,
    required this.videoUrl,
    required this.height,
  });

  @override
  State<_AdminNativeVideoBox> createState() => _AdminNativeVideoBoxState();
}

class _AdminNativeVideoBoxState extends State<_AdminNativeVideoBox> {
  VideoPlayerController? _vp;
  bool _initialized = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _initPlayer();
  }

  Future<void> _initPlayer() async {
    final resolved = ApiConfig.resolveStreamUrl(widget.videoUrl);
    final vpc = VideoPlayerController.networkUrl(Uri.parse(resolved));
    _vp = vpc;
    try {
      await vpc.initialize();
      vpc.addListener(() {
        if (mounted) setState(() {});
      });
      if (mounted) setState(() => _initialized = true);
    } catch (_) {
      if (mounted) setState(() => _hasError = true);
    }
  }

  @override
  void dispose() {
    _vp?.pause();
    _vp?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vpc = _vp;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        height: widget.height,
        color: const Color(0xFF0F172A),
        child: _hasError
            ? const Center(child: Text('Unable to load video', style: TextStyle(color: Colors.white70, fontSize: 12)))
            : (!_initialized || vpc == null)
                ? const Center(child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: AspectRatio(
                          aspectRatio: vpc.value.aspectRatio > 0 ? vpc.value.aspectRatio : 16 / 9,
                          child: VideoPlayer(vpc),
                        ),
                      ),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        right: 0,
                        child: Container(
                          color: Colors.black54,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          child: Row(
                            children: [
                              IconButton(
                                iconSize: 22,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                color: Colors.white,
                                icon: Icon(vpc.value.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded),
                                onPressed: () => vpc.value.isPlaying ? vpc.pause() : vpc.play(),
                              ),
                              const SizedBox(width: 8),
                              Expanded(child: VideoProgressIndicator(vpc, allowScrubbing: true)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
      ),
    );
  }
}
