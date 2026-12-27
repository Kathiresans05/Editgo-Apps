import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'web_download_helper.dart';

class CaptionPresetItem {
  final String id;
  final String name;
  final String description;
  final String creatorInspiration;
  final TextStyle primaryStyle;
  final Color highlightColor;
  final Color strokeColor;
  final double strokeWidth;
  final bool isUppercase;
  final Color badgeColor;

  CaptionPresetItem({
    required this.id,
    required this.name,
    required this.description,
    required this.creatorInspiration,
    required this.primaryStyle,
    required this.highlightColor,
    required this.strokeColor,
    required this.strokeWidth,
    required this.isUppercase,
    required this.badgeColor,
  });
}

class CaptionPresetStudioScreen extends StatefulWidget {
  const CaptionPresetStudioScreen({super.key});

  @override
  State<CaptionPresetStudioScreen> createState() => _CaptionPresetStudioScreenState();
}

class _CaptionPresetStudioScreenState extends State<CaptionPresetStudioScreen> {
  late List<CaptionPresetItem> _presets;
  late CaptionPresetItem _selectedPreset;
  double _fontSize = 24.0;
  bool _forceUppercase = true;
  int _activeWordIndex = 2;

  final TextEditingController _scriptController = TextEditingController(
    text: 'Stop scrolling! Here are 3 viral editing tricks top creators never tell you.',
  );

  @override
  void initState() {
    super.initState();
    _initPresets();
    _selectedPreset = _presets.first;
  }

  @override
  void dispose() {
    _scriptController.dispose();
    super.dispose();
  }

  void _initPresets() {
    _presets = [
      CaptionPresetItem(
        id: 'hormozi_punch',
        name: 'Hormozi Yellow Punch',
        description: 'Bold kinetic subtitles with high-contrast yellow focus highlight',
        creatorInspiration: 'Hormozi Style',
        primaryStyle: const TextStyle(
          color: Color(0xFFFFFDF9),
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
        highlightColor: const Color(0xFFFFE600),
        strokeColor: Colors.black,
        strokeWidth: 3.5,
        isUppercase: true,
        badgeColor: const Color(0xFFB45309),
      ),
      CaptionPresetItem(
        id: 'viral_crimson_pop',
        name: 'Creator Rose Pop',
        description: 'Punchy dynamic subtitles with crisp rose-gold word emphasis',
        creatorInspiration: 'Viral Reels Cut',
        primaryStyle: const TextStyle(
          color: Color(0xFFFFFDF9),
          fontWeight: FontWeight.w900,
          letterSpacing: 0.2,
        ),
        highlightColor: const Color(0xFFFB7185),
        strokeColor: const Color(0xFF23191E),
        strokeWidth: 4.0,
        isUppercase: true,
        badgeColor: const Color(0xFF9F1239),
      ),
      CaptionPresetItem(
        id: 'clean_minimalist',
        name: 'Clean Frosted Minimal',
        description: 'Smooth aesthetic pill subtitles for tutorials and talking-head reels',
        creatorInspiration: 'Clean Tech Style',
        primaryStyle: const TextStyle(
          color: Color(0xFFFFFDF9),
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
        highlightColor: const Color(0xFFFDE68A),
        strokeColor: Colors.transparent,
        strokeWidth: 0.0,
        isUppercase: false,
        badgeColor: const Color(0xFF881337),
      ),
      CaptionPresetItem(
        id: 'amber_cinema',
        name: 'Cinema Gold Serif',
        description: 'Warm golden storytelling subtitle look for vlogs & travel edits',
        creatorInspiration: 'Storytelling Cut',
        primaryStyle: const TextStyle(
          color: Color(0xFFFFFDF9),
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
        highlightColor: const Color(0xFFFBBF24),
        strokeColor: const Color(0xFF1F1619),
        strokeWidth: 3.0,
        isUppercase: false,
        badgeColor: const Color(0xFFD97706),
      ),
    ];
  }

  void _copySrt() {
    final words = _scriptController.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final buffer = StringBuffer();
    int second = 0;

    for (int i = 0; i < words.length; i += 4) {
      final chunk = words.skip(i).take(4).join(' ');
      final startSec = second;
      final endSec = second + 1;
      second += 2;

      buffer.writeln('${(i ~/ 4) + 1}');
      buffer.writeln(
        '00:00:${startSec.toString().padLeft(2, '0')},000 --> 00:00:${endSec.toString().padLeft(2, '0')},500',
      );
      buffer.writeln(_forceUppercase ? chunk.toUpperCase() : chunk);
      buffer.writeln();
    }

    final srtContent = buffer.toString();
    Clipboard.setData(ClipboardData(text: srtContent));
    WebDownloadHelper.downloadTextFile(
      srtContent,
      'EditGo_Subtitles_${_selectedPreset.name.replaceAll(' ', '_')}.srt',
      mimeType: 'text/plain',
    );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: Color(0xFF881337),
        content: Row(
          children: [
            Icon(Icons.check_circle, color: Color(0xFFFFFDF9), size: 18),
            SizedBox(width: 8),
            Text('Subtitle .SRT downloaded & copied to clipboard!'),
          ],
        ),
      ),
    );
  }

  void _copyPremiereXml() {
    final presetName = _selectedPreset.name;
    final xmlSnippet = '''
<!-- EditGo Subtitle Style Preset: $presetName -->
<TitleStyle>
  <FontFamily>Montserrat-Black</FontFamily>
  <FontSize>${_fontSize.toInt()}</FontSize>
  <HighlightColor>${_selectedPreset.highlightColor.toARGB32().toRadixString(16)}</HighlightColor>
  <StrokeWidth>${_selectedPreset.strokeWidth}</StrokeWidth>
  <StrokeColor>${_selectedPreset.strokeColor.toARGB32().toRadixString(16)}</StrokeColor>
  <Uppercase>$_forceUppercase</Uppercase>
</TitleStyle>
''';
    Clipboard.setData(ClipboardData(text: xmlSnippet));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: const Color(0xFF9F1239),
        content: Text('Premiere Pro / CapCut XML preset for "$presetName" copied!'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = _scriptController.text.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

    return Scaffold(
      backgroundColor: const Color(0xFFF6F1EC),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(68),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF5B122F), Color(0xFF881337)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF5B122F).withValues(alpha: 0.22),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFFFFFDF9)),
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 4),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Kinetic Caption Studio', style: TextStyle(color: Color(0xFFFFFDF9), fontSize: 16.5, fontWeight: FontWeight.w800)),
                        Text('Build .SRT subtitle files & style presets', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.copy_rounded, color: Color(0xFFFFFDF9), size: 20),
                    tooltip: 'Download & Copy .SRT',
                    onPressed: _copySrt,
                  ),
                  IconButton(
                    icon: const Icon(Icons.code_rounded, color: Color(0xFFFFFDF9), size: 20),
                    tooltip: 'Copy XML Style',
                    onPressed: _copyPremiereXml,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              // 1. Live 9:16 Vertical Reel Visual Previewer
              Container(
                height: 250,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2D141F), Color(0xFF1A0D13)],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF881337).withValues(alpha: 0.35)),
                ),
                child: Stack(
                  children: [
                    Positioned(
                      top: 12,
                      left: 14,
                      right: 14,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.auto_awesome, color: _selectedPreset.highlightColor, size: 12),
                                const SizedBox(width: 4),
                                Text(
                                  _selectedPreset.creatorInspiration,
                                  style: const TextStyle(color: Color(0xFFFFFDF9), fontSize: 10.5, fontWeight: FontWeight.w700),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.black38,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: const Text('9:16 Reel Stage', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10)),
                          ),
                        ],
                      ),
                    ),
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: words.isEmpty
                            ? const Text('Type a script below to preview captions', style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 13))
                            : Wrap(
                                alignment: WrapAlignment.center,
                                spacing: 6,
                                runSpacing: 4,
                                children: List.generate(words.length, (index) {
                                  final word = words[index];
                                  final isHighlighted = index == _activeWordIndex;
                                  final displayWord = _forceUppercase ? word.toUpperCase() : word;

                                  return GestureDetector(
                                    onTap: () => setState(() => _activeWordIndex = index),
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 200),
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: isHighlighted
                                            ? (_selectedPreset.id == 'clean_minimalist'
                                                ? Colors.white.withValues(alpha: 0.16)
                                                : Colors.black.withValues(alpha: 0.55))
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        displayWord,
                                        style: _selectedPreset.primaryStyle.copyWith(
                                          fontSize: _fontSize,
                                          color: isHighlighted ? _selectedPreset.highlightColor : Colors.white,
                                          shadows: [
                                            if (_selectedPreset.strokeWidth > 0)
                                              Shadow(
                                                color: _selectedPreset.strokeColor,
                                                blurRadius: _selectedPreset.strokeWidth * 2,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                }),
                              ),
                      ),
                    ),
                    const Positioned(
                      bottom: 10,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Text(
                          'Tap any word above to test active speaker highlight',
                          style: TextStyle(color: Color(0xFFFFE4E6), fontSize: 10.5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 2. Preset Style Cards Selector
              const Text('SELECT SUBTITLE STYLE', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.7)),
              const SizedBox(height: 8),

              SizedBox(
                height: 112,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _presets.length,
                  separatorBuilder: (context, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    final preset = _presets[index];
                    final isSelected = _selectedPreset.id == preset.id;

                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedPreset = preset;
                          _forceUppercase = preset.isUppercase;
                        });
                      },
                      child: Container(
                        width: 175,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isSelected ? const Color(0xFFFFF5F7) : const Color(0xFFFFFDF9),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: isSelected ? const Color(0xFF881337) : const Color(0xFFE7DFD8),
                            width: isSelected ? 1.8 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFE4E6),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    preset.creatorInspiration,
                                    style: const TextStyle(color: Color(0xFF881337), fontSize: 9.5, fontWeight: FontWeight.w800),
                                  ),
                                ),
                                if (isSelected)
                                  const Icon(Icons.check_circle, color: Color(0xFF881337), size: 15),
                              ],
                            ),
                            Text(
                              preset.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF1F1619), fontSize: 12.5, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              preset.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: Color(0xFF5C4D52), fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 16),

              // 3. Customization Controls Box
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE7DFD8)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.tune_rounded, color: Color(0xFF881337), size: 18),
                        SizedBox(width: 6),
                        Text('Typography & Motion Tuning', style: TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Caption Size', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12, fontWeight: FontWeight.w600)),
                        Text('${_fontSize.toInt()} px', style: const TextStyle(color: Color(0xFF881337), fontSize: 12, fontWeight: FontWeight.w800)),
                      ],
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: const Color(0xFF881337),
                        inactiveTrackColor: const Color(0xFFE7DFD8),
                        thumbColor: const Color(0xFF9F1239),
                        trackHeight: 3,
                      ),
                      child: Slider(
                        value: _fontSize,
                        min: 16.0,
                        max: 36.0,
                        onChanged: (val) => setState(() => _fontSize = val),
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Force ALL-CAPS', style: TextStyle(color: Color(0xFF5C4D52), fontSize: 12, fontWeight: FontWeight.w600)),
                        Switch(
                          value: _forceUppercase,
                          activeThumbColor: const Color(0xFF881337),
                          activeTrackColor: const Color(0xFFFFE4E6),
                          onChanged: (val) => setState(() => _forceUppercase = val),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 4. Script Text Input
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFDF9),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFE7DFD8)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Audio Script / Transcript', style: TextStyle(color: Color(0xFF1F1619), fontSize: 13.5, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _scriptController,
                      maxLines: 3,
                      style: const TextStyle(color: Color(0xFF1F1619), fontSize: 12.5),
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        hintText: 'Paste spoken script or reel hook...',
                        hintStyle: const TextStyle(color: Color(0xFF8C7A7F), fontSize: 12),
                        filled: true,
                        fillColor: const Color(0xFFF6F1EC),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFFE7DFD8))),
                        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: Color(0xFF881337), width: 1.4)),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // 5. Export Action Buttons
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _copyPremiereXml,
                      icon: const Icon(Icons.code_rounded, size: 16, color: Color(0xFF881337)),
                      label: const Text('Copy XML', style: TextStyle(color: Color(0xFF881337), fontSize: 12.5, fontWeight: FontWeight.w800)),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFFDF9),
                        side: const BorderSide(color: Color(0xFF881337)),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _copySrt,
                      icon: const Icon(Icons.subtitles_rounded, size: 16, color: Colors.white),
                      label: const Text('Export .SRT', style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.bold)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF881337),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
