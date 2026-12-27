import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../config/api_config.dart';
import 'video_player_controller.dart';

Widget buildLiveVideoPlayer({
  required String videoUrl,
  double height = 220,
  LiveVideoController? controller,
}) {
  return _NativeLiveVideoBox(
    key: ValueKey('io-ed-vid-$videoUrl-${controller.hashCode}'),
    videoUrl: videoUrl,
    height: height,
    controller: controller,
  );
}

class _NativeLiveVideoBox extends StatefulWidget {
  final String videoUrl;
  final double height;
  final LiveVideoController? controller;

  const _NativeLiveVideoBox({
    super.key,
    required this.videoUrl,
    required this.height,
    this.controller,
  });

  @override
  State<_NativeLiveVideoBox> createState() => _NativeLiveVideoBoxState();
}

class _NativeLiveVideoBoxState extends State<_NativeLiveVideoBox> {
  VideoPlayerController? _vp;
  bool _initialized = false;
  bool _hasError = false;
  bool _isMuted = false;
  bool _disposed = false;
  int _lastReportedSec = -1;
  bool _lastReportedPlaying = false;
  DateTime? _suppressEventsUntil;
  int? _pendingSyncSec;
  bool? _pendingSyncPlaying;

  @override
  void initState() {
    super.initState();
    _attachController(widget.controller);
    _initPlayer(widget.videoUrl);
  }

  bool _isSuppressed() {
    final until = _suppressEventsUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _suppressBriefly([int ms = 500]) {
    _suppressEventsUntil = DateTime.now().add(Duration(milliseconds: ms));
  }

  Future<void> _initPlayer(String rawUrl) async {
    await _disposePlayerOnly();
    if (_disposed) return;

    final resolved = ApiConfig.resolveStreamUrl(rawUrl);
    if (resolved.isEmpty) {
      if (mounted) setState(() => _hasError = true);
      return;
    }

    final vpc = VideoPlayerController.networkUrl(Uri.parse(resolved));
    _vp = vpc;

    try {
      await vpc.initialize();
      if (_disposed || _vp != vpc) {
        await vpc.dispose();
        return;
      }
      vpc.addListener(_onPlayerTick);
      final durSec = vpc.value.duration.inSeconds;
      if (durSec > 0) {
        widget.controller?.onDurationKnown?.call(durSec);
      }
      if (mounted) {
        setState(() {
          _initialized = true;
          _hasError = false;
        });
      }
      if (_pendingSyncSec != null && _pendingSyncPlaying != null) {
        await _applySync(vpc, _pendingSyncSec!, _pendingSyncPlaying!);
        _pendingSyncSec = null;
        _pendingSyncPlaying = null;
      }
    } catch (_) {
      if (mounted && _vp == vpc) {
        setState(() {
          _initialized = false;
          _hasError = true;
        });
      }
    }
  }

  void _onPlayerTick() {
    final vpc = _vp;
    if (vpc == null || _disposed || !vpc.value.isInitialized) return;

    final curSec = vpc.value.position.inSeconds;
    if (curSec != _lastReportedSec) {
      _lastReportedSec = curSec;
      widget.controller?.onTimeChanged?.call(curSec);
    }

    final playing = vpc.value.isPlaying;
    if (playing != _lastReportedPlaying) {
      _lastReportedPlaying = playing;
      if (!_isSuppressed()) {
        widget.controller?.onPlayStateChanged?.call(playing);
      }
    }

    if (mounted) setState(() {});
  }

  void _attachController(LiveVideoController? controller) {
    controller?.attach(
      onSeek: (sec) async {
        final vpc = _vp;
        if (vpc == null || !_initialized || _disposed) {
          _pendingSyncSec = sec;
          return;
        }
        if ((vpc.value.position.inSeconds - sec).abs() >= 1) {
          _suppressBriefly();
          await vpc.seekTo(Duration(seconds: sec));
        }
      },
      onSync: (sec, playing) async {
        final vpc = _vp;
        if (vpc == null || !_initialized || _disposed) {
          _pendingSyncSec = sec;
          _pendingSyncPlaying = playing;
          return;
        }
        await _applySync(vpc, sec, playing);
      },
      onDispose: () {
        _disposePlayerOnly();
      },
    );
  }

  Future<void> _applySync(VideoPlayerController vpc, int sec, bool playing) async {
    if (_disposed) return;
    _suppressBriefly();
    final threshold = playing ? 2 : 1;
    if ((vpc.value.position.inSeconds - sec).abs() >= threshold) {
      await vpc.seekTo(Duration(seconds: sec));
    }
    if (playing && !vpc.value.isPlaying) {
      await vpc.play();
    } else if (!playing && vpc.value.isPlaying) {
      await vpc.pause();
    }
  }

  Future<void> _disposePlayerOnly() async {
    final old = _vp;
    _vp = null;
    _initialized = false;
    if (old != null) {
      try {
        old.removeListener(_onPlayerTick);
        if (old.value.isInitialized && old.value.isPlaying) {
          await old.pause();
        }
        await old.dispose();
      } catch (_) {}
    }
  }

  Future<void> _togglePlayPause() async {
    final vpc = _vp;
    if (vpc == null || !_initialized) return;
    if (vpc.value.isPlaying) {
      await vpc.pause();
      widget.controller?.onPlayStateChanged?.call(false);
    } else {
      await vpc.play();
      widget.controller?.onPlayStateChanged?.call(true);
    }
  }

  Future<void> _toggleMute() async {
    final vpc = _vp;
    if (vpc == null || !_initialized) return;
    final nextMuted = !_isMuted;
    await vpc.setVolume(nextMuted ? 0.0 : 1.0);
    if (mounted) setState(() => _isMuted = nextMuted);
  }

  @override
  void didUpdateWidget(covariant _NativeLiveVideoBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.detach();
      _attachController(widget.controller);
    }
    if (oldWidget.videoUrl != widget.videoUrl) {
      _initPlayer(widget.videoUrl);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    widget.controller?.detach();
    _disposePlayerOnly();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vpc = _vp;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        height: widget.height,
        color: const Color(0xFF14100E),
        child: _hasError
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline_rounded, color: Colors.orangeAccent, size: 28),
                    SizedBox(height: 6),
                    Text('Unable to load video stream', style: TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              )
            : (!_initialized || vpc == null)
                ? const Center(child: CircularProgressIndicator(color: Color(0xFFBE123C), strokeWidth: 2.5))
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
                                onPressed: _togglePlayPause,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: VideoProgressIndicator(
                                  vpc,
                                  allowScrubbing: true,
                                  colors: const VideoProgressColors(
                                    playedColor: Color(0xFFBE123C),
                                    bufferedColor: Colors.white24,
                                    backgroundColor: Colors.white12,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              IconButton(
                                iconSize: 19,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                                color: Colors.white70,
                                icon: Icon(_isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded),
                                onPressed: _toggleMute,
                              ),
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
