import 'package:flutter/material.dart';
import 'video_player_stub.dart'
    if (dart.library.html) 'video_player_web.dart'
    if (dart.library.io) 'video_player_io.dart';

class AdminVideoPlayerWidget extends StatelessWidget {
  final String videoUrl;
  final double height;

  const AdminVideoPlayerWidget({
    super.key,
    required this.videoUrl,
    this.height = 240,
  });

  @override
  Widget build(BuildContext context) {
    return buildAdminVideoPlayer(videoUrl: videoUrl, height: height);
  }
}
