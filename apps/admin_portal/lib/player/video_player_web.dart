// ignore_for_file: avoid_web_libraries_in_flutter, deprecated_member_use
import 'dart:html' as html;
import 'dart:ui_web' as ui_web;
import 'package:flutter/material.dart';

int _adminVidSeq = 0;

Widget buildAdminVideoPlayer({required String videoUrl, double height = 240}) {
  return _AdminWebVideoBox(
    key: ValueKey('adm-vid-$videoUrl'),
    videoUrl: videoUrl,
    height: height,
  );
}

class _AdminWebVideoBox extends StatefulWidget {
  final String videoUrl;
  final double height;

  const _AdminWebVideoBox({
    super.key,
    required this.videoUrl,
    required this.height,
  });

  @override
  State<_AdminWebVideoBox> createState() => _AdminWebVideoBoxState();
}

class _AdminWebVideoBoxState extends State<_AdminWebVideoBox> {
  late final String _viewType;
  html.VideoElement? _video;

  @override
  void initState() {
    super.initState();
    _adminVidSeq++;
    _viewType = 'editgo-admin-video-$_adminVidSeq';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (int _) {
      final v = html.VideoElement()
        ..src = widget.videoUrl
        ..controls = true
        ..preload = 'metadata'
        ..setAttribute('playsinline', 'true')
        ..style.width = '100%'
        ..style.height = '100%'
        ..style.backgroundColor = '#0F172A'
        ..style.objectFit = 'contain'
        ..style.borderRadius = '12px';
      _video = v;
      return v;
    });
  }

  @override
  void dispose() {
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        height: widget.height,
        color: const Color(0xFF0F172A),
        child: HtmlElementView(viewType: _viewType),
      ),
    );
  }
}
