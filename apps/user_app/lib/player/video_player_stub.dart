import 'package:flutter/material.dart';
import 'video_player_controller.dart';

Widget buildLiveVideoPlayer({
  required String videoUrl,
  double height = 220,
  LiveVideoController? controller,
}) {
  return Container(
    width: double.infinity,
    height: height,
    decoration: BoxDecoration(
      color: const Color(0xFF241914),
      borderRadius: BorderRadius.circular(14),
    ),
    alignment: Alignment.center,
    padding: const EdgeInsets.all(16),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(Icons.videocam_rounded, color: Color(0xFFBE123C), size: 38),
        const SizedBox(height: 8),
        const Text(
          'Use Download .mp4 to open on this device',
          style: TextStyle(color: Color(0xFFFAF6F0), fontSize: 12, fontWeight: FontWeight.w600),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(
          videoUrl,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFFC8B8A6), fontSize: 10),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
