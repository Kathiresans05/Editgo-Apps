import 'package:flutter/material.dart';
import 'video_player_controller.dart';
import 'video_player_stub.dart'
    if (dart.library.html) 'video_player_web.dart'
    if (dart.library.io) 'video_player_io.dart';

class LiveVideoPlayerWidget extends StatelessWidget {
  final String videoUrl;
  final double height;
  final LiveVideoController? controller;

  const LiveVideoPlayerWidget({
    super.key,
    required this.videoUrl,
    this.height = 220,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    return buildLiveVideoPlayer(
      videoUrl: videoUrl,
      height: height,
      controller: controller,
    );
  }
}
