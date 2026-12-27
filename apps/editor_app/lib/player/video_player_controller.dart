import 'package:flutter/foundation.dart';

class LiveVideoController {
  final ValueChanged<int>? onTimeChanged;
  final ValueChanged<int>? onDurationKnown;
  final ValueChanged<bool>? onPlayStateChanged;
  final ValueChanged<int>? onUserSeeked;

  void Function(int seconds)? _seekHandler;
  void Function(int seconds, bool playing)? _syncHandler;
  VoidCallback? _disposeHandler;

  LiveVideoController({
    this.onTimeChanged,
    this.onDurationKnown,
    this.onPlayStateChanged,
    this.onUserSeeked,
  });

  void attach({
    required void Function(int seconds) onSeek,
    required void Function(int seconds, bool playing) onSync,
    VoidCallback? onDispose,
  }) {
    _seekHandler = onSeek;
    _syncHandler = onSync;
    _disposeHandler = onDispose;
  }

  void detach() {
    _seekHandler = null;
    _syncHandler = null;
    _disposeHandler = null;
  }

  void stopAndDispose() {
    _disposeHandler?.call();
    detach();
  }

  void seekTo(int seconds) {
    _seekHandler?.call(seconds);
  }

  void syncPlayback({required int seconds, required bool isPlaying}) {
    _syncHandler?.call(seconds, isPlaying);
  }
}
