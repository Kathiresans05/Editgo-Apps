// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:async';
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';
import 'video_player_controller.dart';

int _viewSequence = 0;

Widget buildLiveVideoPlayer({
  required String videoUrl,
  double height = 220,
  LiveVideoController? controller,
}) {
  return _WebLiveVideoBox(
    key: ValueKey('web-vid-$videoUrl-${controller.hashCode}'),
    videoUrl: videoUrl,
    height: height,
    controller: controller,
  );
}

class _WebLiveVideoBox extends StatefulWidget {
  final String videoUrl;
  final double height;
  final LiveVideoController? controller;

  const _WebLiveVideoBox({
    super.key,
    required this.videoUrl,
    required this.height,
    this.controller,
  });

  @override
  State<_WebLiveVideoBox> createState() => _WebLiveVideoBoxState();
}

class _WebLiveVideoBoxState extends State<_WebLiveVideoBox> {
  late final String _viewType;
  html.VideoElement? _video;
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _disposed = false;
  DateTime? _suppressEventsUntil;
  int? _pendingSyncSecond;
  bool? _pendingSyncPlaying;

  @override
  void initState() {
    super.initState();
    _viewSequence++;
    final seq = _viewSequence;
    _viewType = 'editgo-user-video-$seq';

    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int viewId) {
      final video = html.VideoElement()
        ..src = widget.videoUrl
        ..controls = true
        ..preload = 'metadata'
        ..setAttribute('playsinline', 'true')
        ..id = 'editgo-user-vid-$seq'
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.backgroundColor = '#14100E'
        ..style.objectFit = 'contain'
        ..style.borderRadius = '12px';

      _video = video;

      _subs.add(video.onLoadedMetadata.listen((_) {
        if (_disposed) return;
        final dur = video.duration;
        if (!dur.isNaN && !dur.isInfinite && dur > 0) {
          widget.controller?.onDurationKnown?.call(dur.round());
        }
        if (_pendingSyncSecond != null && _pendingSyncPlaying != null) {
          _applySyncToElement(video, _pendingSyncSecond!, _pendingSyncPlaying!);
          _pendingSyncSecond = null;
          _pendingSyncPlaying = null;
        }
      }));

      _subs.add(video.onTimeUpdate.listen((_) {
        if (_disposed) return;
        final cur = video.currentTime;
        if (!cur.isNaN && !cur.isInfinite) {
          widget.controller?.onTimeChanged?.call(cur.floor());
        }
      }));

      _subs.add(video.onPlay.listen((_) {
        if (_disposed || _isSuppressed()) return;
        widget.controller?.onPlayStateChanged?.call(true);
      }));

      _subs.add(video.onPause.listen((_) {
        if (_disposed || _isSuppressed()) return;
        widget.controller?.onPlayStateChanged?.call(false);
      }));

      _subs.add(video.onSeeked.listen((_) {
        if (_disposed || _isSuppressed()) return;
        final cur = video.currentTime;
        if (!cur.isNaN && !cur.isInfinite) {
          widget.controller?.onUserSeeked?.call(cur.round());
        }
      }));

      _subs.add(html.window.onPageHide.listen((_) {
        _releaseVideoElement();
      }));

      if (_pendingSyncSecond != null && _pendingSyncPlaying != null) {
        _applySyncToElement(video, _pendingSyncSecond!, _pendingSyncPlaying!);
      }

      return video;
    });

    _attachController(widget.controller);
  }

  bool _isSuppressed() {
    final until = _suppressEventsUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  void _suppressBriefly([int ms = 500]) {
    _suppressEventsUntil = DateTime.now().add(Duration(milliseconds: ms));
  }

  void _attachController(LiveVideoController? controller) {
    controller?.attach(
      onSeek: (sec) {
        final v = _video;
        if (v == null || _disposed) {
          _pendingSyncSecond = sec;
          return;
        }
        final target = sec.toDouble();
        if (v.readyState >= 1 && (v.currentTime - target).abs() >= 0.8) {
          _suppressBriefly();
          v.currentTime = target;
        } else if (v.readyState == 0) {
          _pendingSyncSecond = sec;
        }
      },
      onSync: (sec, playing) {
        final v = _video;
        if (v == null || _disposed) {
          _pendingSyncSecond = sec;
          _pendingSyncPlaying = playing;
          return;
        }
        _applySyncToElement(v, sec, playing);
      },
      onDispose: _releaseVideoElement,
    );
  }

  void _applySyncToElement(html.VideoElement v, int sec, bool playing) {
    if (_disposed) return;
    _suppressBriefly();
    final target = sec.toDouble();
    final driftThreshold = playing ? 2.0 : 0.8;
    if (v.readyState >= 1) {
      if ((v.currentTime - target).abs() >= driftThreshold) {
        v.currentTime = target;
      }
    } else {
      _pendingSyncSecond = sec;
      _pendingSyncPlaying = playing;
    }

    if (playing && v.paused) {
      _safePlay(v);
    } else if (!playing && !v.paused) {
      v.pause();
    }
  }

  Future<void> _safePlay(html.VideoElement v) async {
    if (_disposed) return;
    try {
      await v.play();
    } catch (_) {
      if (_disposed) return;
      try {
        v.muted = true;
        await v.play();
      } catch (_) {}
    }
  }

  void _releaseVideoElement() {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    final v = _video;
    _video = null;
    if (v != null) {
      try {
        v.pause();
        v.muted = true;
        v.src = '';
        v.removeAttribute('src');
        v.load();
        v.remove();
      } catch (_) {}
    }
  }

  @override
  void didUpdateWidget(covariant _WebLiveVideoBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.detach();
      _attachController(widget.controller);
    }
    if (oldWidget.videoUrl != widget.videoUrl) {
      final v = _video;
      if (v != null) {
        _suppressBriefly();
        v.pause();
        v.src = widget.videoUrl;
        v.load();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    widget.controller?.detach();
    _releaseVideoElement();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        width: double.infinity,
        height: widget.height,
        color: const Color(0xFF14100E),
        child: HtmlElementView(viewType: _viewType),
      ),
    );
  }
}
