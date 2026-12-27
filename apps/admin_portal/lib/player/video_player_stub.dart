import 'package:flutter/material.dart';

Widget buildAdminVideoPlayer({required String videoUrl, double height = 240}) {
  return Container(
    width: double.infinity,
    height: height,
    decoration: BoxDecoration(
      color: const Color(0xFF1E293B),
      borderRadius: BorderRadius.circular(12),
    ),
    alignment: Alignment.center,
    child: Text(
      videoUrl,
      style: const TextStyle(color: Colors.white70, fontSize: 11),
      textAlign: TextAlign.center,
    ),
  );
}
