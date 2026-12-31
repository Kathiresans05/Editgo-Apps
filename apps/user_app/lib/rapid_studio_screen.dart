import 'package:file_picker/file_picker.dart';
import 'online_editors_screen.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'order_timeline_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:math';
import 'player/video_player_controller.dart';
import 'player/video_player_widget.dart';
import 'services/audio_voice_service.dart';
import 'config/api_config.dart';
import 'navigation/app_navigation.dart';
import 'services/auth_http.dart';

class RapidStudioScreen extends StatefulWidget {
  final String categoryName;
  final int basePrice;
  final int? minPrice;
  final int? maxPrice;
  final int? maxDurationSeconds;
  final Map<String, dynamic>? initialEditor;
  final String? initialPromoCode;

  const RapidStudioScreen({
    super.key,
    required this.categoryName,
    required this.basePrice,
    this.minPrice,
    this.maxPrice,
    this.maxDurationSeconds,
    this.initialEditor,
    this.initialPromoCode,
  });

  @override
  State<RapidStudioScreen> createState() => _RapidStudioScreenState();
}

class _RapidStudioScreenState extends State<RapidStudioScreen> with TickerProviderStateMixin, WidgetsBindingObserver {
  bool _isUploading = false;
  bool _isVideoUploaded = false;
  double _uploadProgress = 0.0;
  String? _uploadedFilename;
  int _uploadedFileSize = 0;

  late final LiveVideoController _mainVideoController;
  late final LiveVideoController _refVideoController;

  // Real Voice Instruction Recording & Playback
  bool _isRecordingVoice = false;
  bool _isUploadingVoice = false;
  bool _isPlayingVoice = false;
  int _voiceDurationSeconds = 0;
  int _recordedSecondsTemp = 0;
  Timer? _voiceTimer;
  String? _voiceInstructionUrl;

  // Optional Reference Video upload OR URL link
  bool _isRefUploading = false;
  bool _isRefUploaded = false;
  String? _refStoredFilename;
  String? _refOriginalName;
  final TextEditingController _referenceLinkController = TextEditingController();
  final TextEditingController _instructionsController = TextEditingController();
  
  // Admin-Controlled Pricing & Video Length Limit
  late int _minPrice;
  late int _maxPrice;
  late int _maxDurationSeconds;
  String? _limitErrorText;

  // Dynamic Pricing & ETA
  int _videoDuration = 0; // seconds
  int _finalPrice = 0;
  int _etaMins = 15;
  double _walletBalance = 0.0;
  bool _walletLoaded = false;

  // Editor Assignment Options
  String _assignmentMode = 'AUTO'; // 'AUTO' or 'CUSTOMER_CHOSEN'
  Map<String, dynamic>? _selectedEditor;
  bool _showReferenceTools = false;
  bool _showRefPreview = false;

  List<Map<String, dynamic>> _onlineEditors = [];

  late AnimationController _waveformController;
  Timer? _draftSaveDebounce;

  String get _draftKey => 'rapid_draft_${widget.categoryName.toLowerCase().replaceAll(' ', '_')}';

  bool get _hasActiveOperation =>
      _isUploading || _isRefUploading || _isRecordingVoice || _isSubmittingOrder;

  void _scheduleSaveDraft() {
    _draftSaveDebounce?.cancel();
    _draftSaveDebounce = Timer(const Duration(milliseconds: 500), _persistDraft);
  }

  Future<void> _persistDraft() async {
    try {
      const storage = FlutterSecureStorage();
      final payload = jsonEncode({
        'instructions': _instructionsController.text,
        'referenceLink': _referenceLinkController.text,
        'promoCode': _promoController.text,
        'assignmentMode': _assignmentMode,
        'uploadedFilename': _uploadedFilename ?? '',
        'videoDuration': _videoDuration,
        'finalPrice': _finalPrice,
        'etaMins': _etaMins,
        'voiceInstructionUrl': _voiceInstructionUrl ?? '',
        'voiceDurationSeconds': _voiceDurationSeconds,
        'refStoredFilename': _refStoredFilename ?? '',
        'refOriginalName': _refOriginalName ?? '',
      });
      await storage.write(key: _draftKey, value: payload);
    } catch (_) {}
  }

  Future<void> _restoreSavedDraft() async {
    try {
      const storage = FlutterSecureStorage();
      final raw = await storage.read(key: _draftKey);
      if (raw == null || raw.isEmpty || !mounted) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      setState(() {
        final instr = (data['instructions'] ?? '').toString();
        final refLink = (data['referenceLink'] ?? '').toString();
        final promo = (data['promoCode'] ?? '').toString();
        if (instr.isNotEmpty) _instructionsController.text = instr;
        if (refLink.isNotEmpty) _referenceLinkController.text = refLink;
        if (promo.isNotEmpty && _promoController.text.isEmpty) _promoController.text = promo;
        final upName = (data['uploadedFilename'] ?? '').toString();
        if (upName.isNotEmpty) {
          _uploadedFilename = upName;
          _isVideoUploaded = true;
          _videoDuration = (data['videoDuration'] is num) ? (data['videoDuration'] as num).toInt() : 15;
          _finalPrice = (data['finalPrice'] is num) ? (data['finalPrice'] as num).toInt() : _minPrice;
          _etaMins = (data['etaMins'] is num) ? (data['etaMins'] as num).toInt() : 15;
        }
        final voiceUrl = (data['voiceInstructionUrl'] ?? '').toString();
        if (voiceUrl.isNotEmpty) {
          _voiceInstructionUrl = voiceUrl;
          _voiceDurationSeconds = (data['voiceDurationSeconds'] is num) ? (data['voiceDurationSeconds'] as num).toInt() : 0;
        }
        final refStored = (data['refStoredFilename'] ?? '').toString();
        if (refStored.isNotEmpty) {
          _refStoredFilename = refStored;
          _refOriginalName = (data['refOriginalName'] ?? 'Reference Clip').toString();
          _isRefUploaded = true;
        }
      });
    } catch (_) {}
  }

  Future<void> _clearSavedDraft() async {
    _draftSaveDebounce?.cancel();
    try {
      const storage = FlutterSecureStorage();
      await storage.delete(key: _draftKey);
    } catch (_) {}
  }

  Future<void> _fetchLiveEditors() async {
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final List<dynamic> data = jsonDecode(res.body);
        if (mounted) {
          setState(() {
            _onlineEditors = data.map((e) => Map<String, dynamic>.from(e)).toList();
          });
        }
      }
    } catch (_) {}
  }

  Future<void> _fetchAdminCategoryPricing() async {
    try {
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/services'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200) {
        final List<dynamic> list = jsonDecode(res.body);
        for (final raw in list) {
          final m = Map<String, dynamic>.from(raw);
          if ((m['title'] ?? '').toString().toLowerCase() == widget.categoryName.toLowerCase()) {
            if (!mounted) return;
            setState(() {
              _minPrice = ((m['minPrice'] ?? m['basePrice'] ?? _minPrice) as num).toInt();
              _maxPrice = ((m['maxPrice'] ?? _maxPrice) as num).toInt();
              _maxDurationSeconds = max(15, ((m['maxDurationSeconds'] ?? _maxDurationSeconds) as num).toInt());
              _etaMins = ((m['etaMinutes'] ?? _etaMins) as num).toInt();
              if (_isVideoUploaded && _videoDuration > 0) {
                _finalPrice = _calculateAdminPrice(_videoDuration);
              } else {
                _finalPrice = max(1, _minPrice - _discount);
              }
            });
            break;
          }
        }
      }
    } catch (_) {}
  }

  int _calculateAdminPrice(int durationSeconds) {
    if (_maxDurationSeconds <= 0) return max(1, _minPrice - _discount);
    final clamped = durationSeconds.clamp(0, _maxDurationSeconds);
    final scaled = _minPrice + ((_maxPrice - _minPrice) * (clamped / _maxDurationSeconds));
    return max(1, scaled.round() - _discount);
  }

  @override
  void initState() {
    super.initState();
    _minPrice = widget.minPrice ?? widget.basePrice;
    _maxPrice = widget.maxPrice ?? max(_minPrice + 40, _minPrice * 2);
    _maxDurationSeconds = max(15, widget.maxDurationSeconds ?? 180);
    _finalPrice = _minPrice;
    if (widget.initialEditor != null) {
      _selectedEditor = widget.initialEditor;
      _assignmentMode = 'CUSTOMER_CHOSEN';
    }
    if (widget.initialPromoCode != null && widget.initialPromoCode!.trim().isNotEmpty) {
      _promoController.text = widget.initialPromoCode!.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _validatePromoCode();
      });
    }
    _fetchAdminCategoryPricing();
    _fetchLiveEditors();
    _fetchWalletBalance();
    _mainVideoController = LiveVideoController(
      onDurationKnown: (durSec) {
        if (!mounted || durSec <= 0) return;
        if (durSec > _maxDurationSeconds) {
          final maxLabel = _formatDuration(_maxDurationSeconds);
          final actualLabel = _formatDuration(durSec);
          setState(() {
            _isVideoUploaded = false;
            _uploadedFilename = null;
            _videoDuration = 0;
            _finalPrice = max(1, _minPrice - _discount);
            _limitErrorText =
                'Uploaded clip is $actualLabel, but ${widget.categoryName} allows max $maxLabel (${_maxDurationSeconds ~/ 60} mins). Please upload a shorter clip.';
          });
          _showToast(
            'Max $maxLabel allowed for ${widget.categoryName}!',
            isError: true,
            icon: Icons.timer_off_rounded,
          );
          return;
        }
        setState(() {
          _limitErrorText = null;
          _videoDuration = durSec;
          _finalPrice = _calculateAdminPrice(durSec);
          _etaMins = max(10, 15 + (_videoDuration ~/ 15));
        });
      },
    );
    _refVideoController = LiveVideoController();
    _waveformController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);
    WidgetsBinding.instance.addObserver(this);
    _instructionsController.addListener(_scheduleSaveDraft);
    _referenceLinkController.addListener(_scheduleSaveDraft);
    _promoController.addListener(_scheduleSaveDraft);
    _restoreSavedDraft();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      AudioVoiceService.stop();
      if (_isPlayingVoice && mounted) setState(() => _isPlayingVoice = false);
      _persistDraft();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftSaveDebounce?.cancel();
    _instructionsController.removeListener(_scheduleSaveDraft);
    _referenceLinkController.removeListener(_scheduleSaveDraft);
    _promoController.removeListener(_scheduleSaveDraft);
    _voiceTimer?.cancel();
    AudioVoiceService.cancelRecording();
    AudioVoiceService.stop();
    _waveformController.dispose();
    _referenceLinkController.dispose();
    _instructionsController.dispose();
    _promoController.dispose();
    super.dispose();
  }

  void _showToast(String message, {bool isError = false, IconData? icon}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
        duration: const Duration(seconds: 2),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        content: Center(
          heightFactor: 1,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: isError ? const Color(0xFFDC2626) : const Color(0xFF1F2937),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.16),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon ?? (isError ? Icons.error_outline_rounded : Icons.check_circle_rounded),
                  color: isError ? Colors.white : const Color(0xFF4ADE80),
                  size: 18,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isUploadingVoice) return;

    if (!_isRecordingVoice) {
      AudioVoiceService.stop();
      setState(() => _isPlayingVoice = false);
      final started = await AudioVoiceService.startRecording();
      if (!mounted) return;
      if (!started) {
        _showToast('Allow mic permission in browser to record.', isError: true, icon: Icons.mic_off_rounded);
        return;
      }
      _voiceTimer?.cancel();
      setState(() {
        _isRecordingVoice = true;
        _recordedSecondsTemp = 0;
      });
      _voiceTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || !_isRecordingVoice) return;
        setState(() => _recordedSecondsTemp++);
      });
    } else {
      _voiceTimer?.cancel();
      final durationSec = max(1, _recordedSecondsTemp);
      setState(() {
        _isRecordingVoice = false;
        _isUploadingVoice = true;
      });

      final uploadedUrl = await AudioVoiceService.stopAndUploadRecording();
      if (!mounted) return;

      if (uploadedUrl != null && uploadedUrl.isNotEmpty) {
        setState(() {
          _voiceInstructionUrl = uploadedUrl;
          _voiceDurationSeconds = durationSec;
          _isUploadingVoice = false;
        });
        _showToast('Voice brief attached (${durationSec}s)', icon: Icons.mic_rounded);
      } else {
        setState(() => _isUploadingVoice = false);
        _showToast('Could not capture audio. Try again.', isError: true, icon: Icons.mic_off_rounded);
      }
    }
  }

  void _togglePlayRecordedVoice() {
    if (_voiceInstructionUrl == null || _voiceInstructionUrl!.isEmpty) return;
    if (_isPlayingVoice) {
      AudioVoiceService.stop();
      setState(() => _isPlayingVoice = false);
    } else {
      setState(() => _isPlayingVoice = true);
      AudioVoiceService.speakOrPlay(
        text: '',
        audioUrl: _voiceInstructionUrl,
        onEnded: () {
          if (mounted) {
            setState(() => _isPlayingVoice = false);
          }
        },
      );
    }
  }

  void _clearRecordedVoice() {
    AudioVoiceService.stop();
    setState(() {
      _isPlayingVoice = false;
      _voiceInstructionUrl = null;
      _voiceDurationSeconds = 0;
    });
  }

  Future<void> _pickAndUploadReferenceVideo() async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mov', 'avi', 'mkv', 'webm'],
      );

      if (files.isNotEmpty) {
        final file = files.first;
        final filename = file.name;
        final fileBytes = await file.readAsBytes();

        setState(() {
          _isRefUploading = true;
          _refOriginalName = filename;
        });

        final request = http.MultipartRequest(
          'POST',
          Uri.parse('${ApiConfig.baseUrl}/api/media/upload'),
        );
        request.files.add(
          http.MultipartFile.fromBytes('file', fileBytes, filename: filename),
        );

        final streamedResponse = await AuthHttp.sendMultipart(request);
        final response = await http.Response.fromStream(streamedResponse);

        if (response.statusCode == 200) {
          final resData = jsonDecode(response.body);
          final storedName = (resData['storedName'] ?? filename).toString();
          if (mounted) {
            setState(() {
              _isRefUploading = false;
              _isRefUploaded = true;
              _refStoredFilename = storedName;
              _referenceLinkController.text = '${ApiConfig.baseUrl}/api/media/download/$storedName';
            });
            _showToast('Reference clip attached');
          }
        } else {
          if (mounted) {
            setState(() => _isRefUploading = false);
            _showToast('Reference upload failed (HTTP ${response.statusCode})', isError: true);
          }
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isRefUploading = false);
        _showToast('Cannot reach studio server. Please retry.', isError: true);
      }
    }
  }

  Future<void> _pickAndUploadRealVideo() async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['mp4', 'mov', 'avi', 'mkv', 'webm'],
      );

      if (files.isNotEmpty) {
        final file = files.first;
        final filename = file.name;
        final fileBytes = await file.readAsBytes();
        final fileSize = (await file.length()) ?? fileBytes.length;

        setState(() {
          _isUploading = true;
          _uploadProgress = 0.1;
          _uploadedFilename = filename;
          _uploadedFileSize = fileSize;
        });

        // Upload to Spring Boot Media API
        var request = http.MultipartRequest(
          'POST',
          Uri.parse('${ApiConfig.baseUrl}/api/media/upload'),
        );

        request.files.add(
          http.MultipartFile.fromBytes('file', fileBytes, filename: filename),
        );

        var streamedResponse = await AuthHttp.sendMultipart(request);
        var response = await http.Response.fromStream(streamedResponse);

        if (response.statusCode == 200) {
          final resData = jsonDecode(response.body);
          setState(() {
            _isUploading = false;
            _isVideoUploaded = true;
            _limitErrorText = null;
            _uploadedFilename = resData['storedName'] ?? filename;
            // Provisional estimate until <video> metadata fires onDurationKnown with exact seconds
            final estSec = max(10, min(_maxDurationSeconds, (_uploadedFileSize ~/ 500000) + 15));
            _videoDuration = estSec;
            _finalPrice = _calculateAdminPrice(estSec);
            _etaMins = max(10, 15 + (_videoDuration ~/ 15));
          });
          if (mounted) {
            _showToast('Video ready to preview');
          }
        } else {
          _showUploadError('Upload failed (HTTP ${response.statusCode}). Please retry.');
        }
      }
    } catch (e) {
      _showUploadError('Cannot reach studio server right now.');
    }
  }

  void _showUploadError(String message) {
    if (!mounted) return;
    setState(() {
      _isUploading = false;
      _isVideoUploaded = false;
      _uploadedFilename = null;
    });
    _showToast(message, isError: true);
  }

  @override
  Widget build(BuildContext context) {
    final maxMins = (_maxDurationSeconds / 60).clamp(1, 120);
    final maxStep1Label = maxMins % 1 == 0 ? '${maxMins.toInt()}m' : '${maxMins.toStringAsFixed(1)}m';
    return PopScope(
      canPop: !_hasActiveOperation,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _showToast('Please wait for active upload or submission to complete.', isError: true);
      },
      child: Scaffold(
      backgroundColor: const Color(0xFFF6F2EA),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0D0D0D),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        iconTheme: const IconThemeData(color: Colors.white),
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF0D0D0D), Color(0xFF171717)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            border: Border(bottom: BorderSide(color: Color(0xFF262626), width: 1)),
          ),
        ),
        title: Row(
          children: [
            const Flexible(
              child: Text(
                'Rapid Studio',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                widget.categoryName,
                style: const TextStyle(
                  color: Color(0xFF0F172A),
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(left: 16, right: 16, top: 14, bottom: 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHeroStyleBanner(),
                  const SizedBox(height: 18),

                  _claySectionCard(
                    stepNumber: 1,
                    title: 'Upload Main Footage',
                    accentColors: const [Color(0xFFF43F5E), Color(0xFFE11D48)],
                    trailingBadge: '₹$_minPrice–₹$_maxPrice • Max $maxStep1Label',
                    child: _buildUploadDropzone(),
                  ),

                  const SizedBox(height: 14),
                  _claySectionCard(
                    stepNumber: 2,
                    title: 'Edit Style & Voice Brief',
                    accentColors: const [Color(0xFF0F172A), Color(0xFF334155)],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInstructions(),
                        const SizedBox(height: 12),
                        _buildSecondaryUpload(),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),
                  _claySectionCard(
                    stepNumber: 3,
                    title: 'Assign Editor & Offer',
                    accentColors: const [Color(0xFFE11D48), Color(0xFFBE123C)],
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildEditorAssignmentSection(),
                        const SizedBox(height: 14),
                        _buildPromoCode(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      // Clean Zomato/Blinkit-Style 2-Tier Checkout Dock (Zero Clipping)
      bottomNavigationBar: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.09),
              blurRadius: 20,
              offset: const Offset(0, -6),
            )
          ],
        ),
        child: SafeArea(
          top: false,
          child: Align(
            alignment: centerAlignment,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GestureDetector(
                    onTap: () => _showAddMoneyCheckoutModal(neededAmount: max(100, (_finalPrice - _walletBalance).ceil())),
                    child: Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: (!_walletLoaded || _walletBalance >= _finalPrice)
                            ? const Color(0xFFECFDF5)
                            : const Color(0xFFFFF1F2),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: (!_walletLoaded || _walletBalance >= _finalPrice)
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFFECDD3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.verified_user_rounded, size: 14, color: Color(0xFF0F766E)),
                          const SizedBox(width: 6),
                          const Expanded(
                            child: Text(
                              'EditGo Escrow Protected',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Color(0xFF0F766E),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (_walletLoaded) ...[
                            Text(
                              'Wallet: ₹${_walletBalance.toInt()}',
                              style: TextStyle(
                                color: _walletBalance >= _finalPrice ? const Color(0xFF065F46) : const Color(0xFF0F172A),
                                fontSize: 11,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            if (_walletBalance < _finalPrice) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F172A),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Text(
                                  '+ Add',
                                  style: TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w900),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Studio Total',
                              style: TextStyle(color: Color(0xFF64748B), fontSize: 11, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 1),
                            Row(
                              children: [
                                Text(
                                  '\u20B9$_finalPrice',
                                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 23, fontWeight: FontWeight.w900),
                                ),
                                if (_isVideoUploaded) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFF1F2),
                                      border: Border.all(color: const Color(0xFFFECDD3)),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      '~${_etaMins}m ETA',
                                      style: const TextStyle(color: Color(0xFFBE123C), fontSize: 10.5, fontWeight: FontWeight.w800),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        decoration: BoxDecoration(
                          gradient: (_isVideoUploaded && !_isSubmittingOrder)
                              ? const LinearGradient(colors: [Color(0xFFF43F5E), Color(0xFFE11D48)], begin: Alignment.topLeft, end: Alignment.bottomRight)
                              : null,
                          color: (_isVideoUploaded && !_isSubmittingOrder) ? null : const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: (_isVideoUploaded && !_isSubmittingOrder)
                              ? [
                                  BoxShadow(
                                    color: const Color(0xFF0F172A).withValues(alpha: 0.34),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ]
                              : null,
                        ),
                        child: ElevatedButton(
                          onPressed: (_isVideoUploaded && !_isSubmittingOrder) ? () => _handlePlaceOrder() : null,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            disabledBackgroundColor: Colors.transparent,
                            foregroundColor: Colors.white,
                            disabledForegroundColor: const Color(0xFF94A3B8),
                            shadowColor: Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13.5),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            elevation: 0,
                          ),
                          child: _isSubmittingOrder
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('Place Order', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
                                    SizedBox(width: 6),
                                    Icon(Icons.arrow_forward_rounded, size: 17),
                                  ],
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    );
  }

  Alignment get centerAlignment => Alignment.center;

  ({String asset, Color studioBg, Color titleColor, Color subColor, Color chipBg}) _heroVisual() {
    final t = widget.categoryName.toLowerCase();
    if (t.contains('reel')) {
      return (asset: 'assets/images/cat_reels.jpg', studioBg: const Color(0xFFF9C80E), titleColor: const Color(0xFF5D1049), subColor: const Color(0xFF78350F), chipBg: Colors.white.withValues(alpha: 0.72));
    }
    if (t.contains('short')) {
      return (asset: 'assets/images/cat_shorts.jpg', studioBg: const Color(0xFFFCE2BE), titleColor: const Color(0xFF00695C), subColor: const Color(0xFF0F172A), chipBg: Colors.white.withValues(alpha: 0.80));
    }
    if (t.contains('cinema')) {
      return (asset: 'assets/images/cat_cinematic.jpg', studioBg: const Color(0xFF00ACA6), titleColor: Colors.white, subColor: const Color(0xFFCCFBF1), chipBg: Colors.black.withValues(alpha: 0.22));
    }
    if (t.contains('wedding')) {
      return (asset: 'assets/images/cat_wedding.jpg', studioBg: const Color(0xFFF4B4CE), titleColor: Colors.white, subColor: const Color(0xFFFFF1F2), chipBg: Colors.black.withValues(alpha: 0.20));
    }
    if (t.contains('podcast')) {
      return (asset: 'assets/images/cat_podcasts.jpg', studioBg: const Color(0xFF2CB5E8), titleColor: Colors.white, subColor: const Color(0xFFE0F2FE), chipBg: Colors.black.withValues(alpha: 0.22));
    }
    if (t.contains('slow')) {
      return (asset: 'assets/images/cat_slowmo.jpg', studioBg: const Color(0xFFF39C12), titleColor: Colors.white, subColor: const Color(0xFFFEF3C7), chipBg: Colors.black.withValues(alpha: 0.22));
    }
    if (t.contains('thumb')) {
      return (asset: 'assets/images/cat_thumbnails.jpg', studioBg: const Color(0xFF6326DC), titleColor: Colors.white, subColor: const Color(0xFFEDE9FE), chipBg: Colors.black.withValues(alpha: 0.24));
    }
    if (t.contains('poster')) {
      return (asset: 'assets/images/cat_posters.png', studioBg: const Color(0xFFF43F5E), titleColor: Colors.white, subColor: const Color(0xFFFFE4E6), chipBg: Colors.black.withValues(alpha: 0.22));
    }
    if (t.contains('product')) {
      return (asset: 'assets/images/cat_product_ads.jpg', studioBg: const Color(0xFF0CAF72), titleColor: Colors.white, subColor: const Color(0xFFD1FAE5), chipBg: Colors.black.withValues(alpha: 0.22));
    }
    if (t.contains('vlog')) {
      return (asset: 'assets/images/cat_vlogs.png', studioBg: const Color(0xFFE11D48), titleColor: Colors.white, subColor: const Color(0xFFFFE4E6), chipBg: Colors.black.withValues(alpha: 0.22));
    }
    if (t.contains('invite')) {
      return (asset: 'assets/images/cat_invites.png', studioBg: const Color(0xFFC4B5FD), titleColor: const Color(0xFF4C1D95), subColor: const Color(0xFF5B21B6), chipBg: Colors.white.withValues(alpha: 0.78));
    }
    if (t.contains('logo') || t.contains('intro')) {
      return (asset: 'assets/images/cat_logo_intro.png', studioBg: const Color(0xFF99F6E4), titleColor: const Color(0xFF0F5132), subColor: const Color(0xFF115E59), chipBg: Colors.white.withValues(alpha: 0.78));
    }
    return (asset: 'assets/images/cat_reels.jpg', studioBg: const Color(0xFFF9C80E), titleColor: const Color(0xFF5D1049), subColor: const Color(0xFF78350F), chipBg: Colors.white.withValues(alpha: 0.72));
  }

  Widget _buildHeroStyleBanner() {
    final vis = _heroVisual();
    final maxMins = (_maxDurationSeconds / 60).clamp(1, 120);
    final maxLabel = maxMins % 1 == 0 ? '${maxMins.toInt()}m' : '${maxMins.toStringAsFixed(1)}m';
    return Container(
      width: double.infinity,
      height: 120,
      decoration: BoxDecoration(
        color: vis.studioBg,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: vis.studioBg.withValues(alpha: 0.34),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              right: -2,
              top: 0,
              bottom: 0,
              width: 148,
              child: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [Colors.transparent, Colors.white, Colors.white],
                  stops: [0.0, 0.24, 1.0],
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: Image.asset(
                  vis.asset,
                  fit: BoxFit.cover,
                  alignment: Alignment.bottomCenter,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 134, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: vis.chipBg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Text(
                      'STUDIO RATE • ₹$_minPrice–₹$_maxPrice',
                      style: TextStyle(color: vis.titleColor, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.3),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '${widget.categoryName} Studio',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: vis.titleColor, fontSize: 20, fontWeight: FontWeight.w900, letterSpacing: -0.2),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Max length $maxLabel • Live sync & 4K export',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: vis.subColor, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _claySectionCard({
    required int stepNumber,
    required String title,
    required List<Color> accentColors,
    String? trailingBadge,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Colors.white, Color(0xFFFAFBFD)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white, width: 1.8),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F172A).withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
          BoxShadow(
            color: accentColors.last.withValues(alpha: 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: accentColors, begin: Alignment.topLeft, end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: accentColors.last.withValues(alpha: 0.34),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    '0$stepNumber',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11.5),
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 15.5, fontWeight: FontWeight.w900),
                ),
              ),
              if (trailingBadge != null) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF1F2),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0xFFFECDD3)),
                  ),
                  child: Text(
                    trailingBadge,
                    style: const TextStyle(color: Color(0xFF0F172A), fontSize: 10.5, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }

  Widget _buildUploadDropzone() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_limitErrorText != null)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFFCA5A5)),
            ),
            child: Row(
              children: [
                const Icon(Icons.error_outline_rounded, size: 18, color: Color(0xFFDC2626)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _limitErrorText!,
                    style: const TextStyle(color: Color(0xFF991B1B), fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        GestureDetector(
          onTap: _isUploading || _isVideoUploaded ? null : _pickAndUploadRealVideo,
          child: Container(
            height: _isVideoUploaded ? null : 172,
            width: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _isVideoUploaded
                    ? [const Color(0xFF0F172A), const Color(0xFF1E293B)]
                    : [const Color(0xFFF8FAFF), const Color(0xFFFFF1F2)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: _isVideoUploaded ? const Color(0xFF334155) : const Color(0xFFFECDD3),
                width: 1.4,
              ),
              boxShadow: _isVideoUploaded
                  ? [
                      BoxShadow(
                        color: const Color(0xFF0F172A).withValues(alpha: 0.22),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: _isUploading
                ? _buildUploadingState()
                : _isVideoUploaded
                    ? _buildUploadedState()
                    : _buildEmptyState(),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final maxMins = (_maxDurationSeconds / 60).clamp(1, 120);
    final maxLabel = maxMins % 1 == 0 ? '${maxMins.toInt()} mins' : '${maxMins.toStringAsFixed(1)} mins';
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFFF43F5E), Color(0xFFE11D48)], begin: Alignment.topLeft, end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0F172A).withValues(alpha: 0.34),
                blurRadius: 12,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: const Icon(Icons.cloud_upload_rounded, size: 32, color: Colors.white),
        ),
        const SizedBox(height: 14),
        const Text('Tap to Upload Main Clip', style: TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w900, fontSize: 15.5)),
        const SizedBox(height: 5),
        Text('Auto-priced ₹$_minPrice–₹$_maxPrice • Up to $maxLabel', style: const TextStyle(color: Color(0xFF64748B), fontSize: 12.5, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _buildUploadingState() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CircularProgressIndicator(value: _uploadProgress, color: Colors.pink.shade600),
        const SizedBox(height: 16),
        Text('Analyzing Video... ${(_uploadProgress * 100).toInt()}%', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w600)),
      ],
    );
  }

  String _formatDuration(int totalSeconds) {
    final s = max(0, totalSeconds);
    final mins = (s ~/ 60).toString().padLeft(2, '0');
    final secs = (s % 60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  Widget _buildUploadedState() {
    final streamUrl = _uploadedFilename != null
        ? '${ApiConfig.baseUrl}/api/media/stream/${Uri.encodeComponent(_uploadedFilename!)}'
        : '';

    return ClipRRect(
      borderRadius: BorderRadius.circular(17),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (streamUrl.isNotEmpty)
            LiveVideoPlayerWidget(
              videoUrl: streamUrl,
              height: 230,
              controller: _mainVideoController,
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            color: const Color(0xFF0F172A),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_rounded, color: Color(0xFF34D399), size: 15),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Clip Ready',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                      ),
                      Text(
                        '${_formatDuration(_videoDuration)} • ₹$_finalPrice',
                        style: const TextStyle(color: Color(0xFFFDA4AF), fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  onTap: _pickAndUploadRealVideo,
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.swap_horiz_rounded, size: 15, color: Colors.white),
                        SizedBox(width: 4),
                        Text('Replace', style: TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  onTap: () {
                    setState(() {
                      _isVideoUploaded = false;
                      _uploadedFilename = null;
                      _videoDuration = 0;
                      _finalPrice = max(1, _minPrice - _discount);
                      _limitErrorText = null;
                    });
                  },
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEF4444).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: const Icon(Icons.close_rounded, color: Color(0xFFFCA5A5), size: 16),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSecondaryUpload() {
    if (_isRefUploading) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.pink.shade300),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.pink.shade600),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Uploading reference clip (${_refOriginalName ?? 'video'})...',
                style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w600, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }

    if (_isRefUploaded) {
      final refStreamUrl = _refStoredFilename != null
          ? '${ApiConfig.baseUrl}/api/media/stream/${Uri.encodeComponent(_refStoredFilename!)}'
          : '';
      return ClipRRect(
        borderRadius: BorderRadius.circular(13),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(color: const Color(0xFF334155)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.18),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_rounded, color: Color(0xFF34D399), size: 13),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Sample Reference Attached',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5),
                      ),
                    ),
                    if (refStreamUrl.isNotEmpty)
                      InkWell(
                        onTap: () => setState(() => _showRefPreview = !_showRefPreview),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _showRefPreview ? 'Hide' : 'Preview',
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                _showRefPreview ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                                color: Colors.white,
                                size: 14,
                              ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(width: 4),
                    InkWell(
                      onTap: () {
                        setState(() {
                          _isRefUploaded = false;
                          _showRefPreview = false;
                          _refStoredFilename = null;
                          _refOriginalName = null;
                          _referenceLinkController.clear();
                        });
                      },
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(Icons.close_rounded, color: Colors.white.withValues(alpha: 0.72), size: 16),
                      ),
                    ),
                  ],
                ),
              ),
              if (_showRefPreview && refStreamUrl.isNotEmpty)
                LiveVideoPlayerWidget(
                  videoUrl: refStreamUrl,
                  height: 170,
                  controller: _refVideoController,
                ),
            ],
          ),
        ),
      );
    }

    final expanded = _showReferenceTools || _referenceLinkController.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: () => setState(() => _showReferenceTools = !_showReferenceTools),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                const Icon(Icons.link_rounded, size: 18, color: Color(0xFFE11D48)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Add Reference Reel Link or Clip (Optional)',
                    style: TextStyle(color: Color(0xFF0F172A), fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(
                  expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                  color: const Color(0xFF64748B),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: const Color(0xFFCBD5E1)),
            ),
            child: Row(
              children: [
                const Icon(Icons.link_rounded, color: Color(0xFF64748B), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _referenceLinkController,
                    style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13),
                    decoration: const InputDecoration(
                      hintText: 'Paste Instagram or YouTube Reel URL',
                      hintStyle: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _pickAndUploadReferenceVideo,
              icon: const Icon(Icons.upload_file_rounded, size: 16),
              label: const Text('Upload Sample Clip (.mp4, .mov)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700)),
              style: OutlinedButton.styleFrom(
                backgroundColor: const Color(0xFFFFF1F2),
                foregroundColor: const Color(0xFFBE123C),
                side: const BorderSide(color: Color(0xFFFECDD3)),
                padding: const EdgeInsets.symmetric(vertical: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildInstructions() {
    const vibeChips = [
      '⚡ Fast Cuts',
      '📝 Captions',
      '🎵 Beat Sync',
      '🎬 Cinema',
      '🔥 Viral Hook',
    ];
    final currentText = _instructionsController.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: vibeChips.map((chip) {
              final clean = chip.substring(2).trim();
              final active = currentText.toLowerCase().contains(clean.toLowerCase());
              return InkWell(
                onTap: () {
                  setState(() {
                    if (active) return;
                    final existing = _instructionsController.text.trim();
                    _instructionsController.text = existing.isEmpty ? clean : '$existing, $clean';
                  });
                },
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5.5),
                  decoration: BoxDecoration(
                    color: active ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: active ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0)),
                  ),
                  child: Text(
                    chip,
                    style: TextStyle(
                      color: active ? Colors.white : const Color(0xFF334155),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                child: TextField(
                  controller: _instructionsController,
                  maxLines: 2,
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5),
                  decoration: const InputDecoration(
                    hintText: 'Any extra cuts, music, or text notes...',
                    hintStyle: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                    border: InputBorder.none,
                    isDense: true,
                  ),
                ),
              ),
              _buildVoiceInstructionRecorderBar(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVoiceInstructionRecorderBar() {
    if (_isUploadingVoice) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
          color: Colors.pink.shade50.withValues(alpha: 0.6),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.pink.shade700),
            ),
            const SizedBox(width: 10),
            Text(
              'Saving voice note to studio...',
              style: TextStyle(color: Colors.pink.shade800, fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      );
    }

    if (_isRecordingVoice) {
      return InkWell(
        onTap: _toggleVoiceRecording,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Colors.red.shade200)),
            color: Colors.red.shade50,
          ),
          child: Row(
            children: [
              const Icon(Icons.stop_circle_rounded, color: Colors.red, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Recording ${_formatDuration(_recordedSecondsTemp)} — Tap to Stop & Save',
                  style: const TextStyle(color: Colors.red, fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
              AnimatedBuilder(
                animation: _waveformController,
                builder: (context, child) {
                  return Row(
                    children: List.generate(5, (index) {
                      return Container(
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        width: 3,
                        height: 8 + (sin((_waveformController.value * 2 * pi) + index).abs() * 10),
                        color: Colors.red,
                      );
                    }),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    if (_voiceInstructionUrl != null && _voiceInstructionUrl!.isNotEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: const BoxDecoration(
          color: Color(0xFF0F172A),
          borderRadius: BorderRadius.vertical(bottom: Radius.circular(13)),
        ),
        child: Row(
          children: [
            InkWell(
              onTap: _togglePlayRecordedVoice,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: _isPlayingVoice ? const Color(0xFF10B981) : const Color(0xFFE11D48),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isPlayingVoice ? Icons.stop_rounded : Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _isPlayingVoice ? 'Stop' : 'Play',
                      style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Row(
                children: [
                  ...List.generate(6, (idx) {
                    final h = [7.0, 13.0, 9.0, 15.0, 11.0, 7.0][idx];
                    return Container(
                      margin: const EdgeInsets.only(right: 2.5),
                      width: 2.5,
                      height: h,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF43F5E).withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    );
                  }),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Voice Note • ${_voiceDurationSeconds}s',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
            InkWell(
              onTap: _clearRecordedVoice,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Icon(Icons.delete_outline_rounded, color: Colors.white.withValues(alpha: 0.72), size: 18),
              ),
            ),
          ],
        ),
      );
    }

    return InkWell(
      onTap: _toggleVoiceRecording,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
          color: Colors.pink.shade50.withValues(alpha: 0.5),
        ),
        child: Row(
          children: [
            Icon(Icons.mic, color: Colors.pink.shade700, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Tap to Record Voice Note for Editor',
                style: TextStyle(color: Colors.pink.shade700, fontSize: 13, fontWeight: FontWeight.bold),
              ),
            ),
            Row(
              children: List.generate(5, (index) {
                final heights = [8.0, 14.0, 10.0, 16.0, 9.0];
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  width: 3,
                  height: heights[index],
                  decoration: BoxDecoration(
                    color: Colors.pink.shade400,
                    borderRadius: BorderRadius.circular(2),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPromoCode() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _discount > 0 ? Colors.green.shade400 : Colors.grey.shade300),
          ),
          child: Row(
            children: [
              Icon(Icons.local_offer_outlined, color: _discount > 0 ? Colors.green : Colors.grey.shade500, size: 18),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  controller: _promoController,
                  style: const TextStyle(color: Colors.black87),
                  decoration: const InputDecoration(
                    hintText: 'Promo Code (e.g. EDITGO50)',
                    hintStyle: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5),
                    border: InputBorder.none,
                  ),
                ),
              ),
              TextButton(
                onPressed: _validatePromoCode,
                child: Text(_discount > 0 ? 'APPLIED' : 'APPLY', style: TextStyle(color: _discount > 0 ? Colors.green : Colors.pink.shade700, fontWeight: FontWeight.bold)),
              )
            ],
          ),
        ),
        if (_discount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 4),
            child: Text('Coupon discount active: ₹$_discount OFF', style: const TextStyle(color: Colors.green, fontSize: 12, fontWeight: FontWeight.bold)),
          ),
      ],
    );
  }


  Widget _buildEditorAssignmentSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          onTap: () {
            setState(() {
              _assignmentMode = 'AUTO';
              _selectedEditor = null;
            });
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            decoration: BoxDecoration(
              gradient: _assignmentMode == 'AUTO'
                  ? const LinearGradient(colors: [Color(0xFFFFF1F2), Color(0xFFFFE4E6)], begin: Alignment.topLeft, end: Alignment.bottomRight)
                  : const LinearGradient(colors: [Color(0xFFF8FAFC), Color(0xFFF1F5F9)]),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _assignmentMode == 'AUTO' ? const Color(0xFFE11D48) : const Color(0xFFE2E8F0),
                width: _assignmentMode == 'AUTO' ? 1.8 : 1.1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _assignmentMode == 'AUTO' ? const Color(0xFFE11D48) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.bolt_rounded,
                    size: 18,
                    color: _assignmentMode == 'AUTO' ? Colors.white : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Instant Auto-Match',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: _assignmentMode == 'AUTO' ? const Color(0xFF9F1239) : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Fastest available verified editor auto-assigned',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _assignmentMode == 'AUTO' ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                  color: _assignmentMode == 'AUTO' ? const Color(0xFFE11D48) : const Color(0xFFCBD5E1),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        GestureDetector(
          onTap: () {
            setState(() {
              _assignmentMode = 'CUSTOMER_CHOSEN';
              if (_selectedEditor == null && _onlineEditors.isNotEmpty) {
                _selectedEditor = _onlineEditors[0];
              }
            });
            AppNavigation.pushUnique(
              context,
              routeName: 'editors-dir/${widget.categoryName}',
              builder: (context) => OnlineEditorsScreen(
                categoryName: widget.categoryName,
                onSelectEditor: (editor) {
                  setState(() {
                    _selectedEditor = editor;
                    _assignmentMode = 'CUSTOMER_CHOSEN';
                  });
                },
              ),
            );
          },
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
            decoration: BoxDecoration(
              gradient: _assignmentMode == 'CUSTOMER_CHOSEN'
                  ? const LinearGradient(colors: [Color(0xFFF8FAFC), Color(0xFFEFF6FF)], begin: Alignment.topLeft, end: Alignment.bottomRight)
                  : const LinearGradient(colors: [Color(0xFFF8FAFC), Color(0xFFF1F5F9)]),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _assignmentMode == 'CUSTOMER_CHOSEN' ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
                width: _assignmentMode == 'CUSTOMER_CHOSEN' ? 1.8 : 1.1,
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: _assignmentMode == 'CUSTOMER_CHOSEN' ? const Color(0xFF0F172A) : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.people_alt_rounded,
                    size: 18,
                    color: _assignmentMode == 'CUSTOMER_CHOSEN' ? Colors.white : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Choose Your Editor',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                          color: _assignmentMode == 'CUSTOMER_CHOSEN' ? const Color(0xFF0F172A) : const Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Browse portfolios & pick a live specialist manually',
                        style: TextStyle(fontSize: 11.5, color: Colors.grey.shade700, fontWeight: FontWeight.w500),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _assignmentMode == 'CUSTOMER_CHOSEN' ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
                  color: _assignmentMode == 'CUSTOMER_CHOSEN' ? const Color(0xFF0F172A) : const Color(0xFF94A3B8),
                  size: 20,
                ),
              ],
            ),
          ),
        ),
        if (_assignmentMode == 'CUSTOMER_CHOSEN' && _selectedEditor != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF5FF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFE9D5FF)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: Colors.purple.shade100,
                  child: Text(
                    _selectedEditor!['name'].toString().split(' ').map((e) => e.isNotEmpty ? e[0] : '').take(2).join(),
                    style: TextStyle(color: Colors.purple.shade800, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            _selectedEditor!['name'],
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(color: Colors.green, shape: BoxShape.circle),
                          ),
                          const SizedBox(width: 4),
                          const Text('Online', style: TextStyle(color: Colors.green, fontSize: 10, fontWeight: FontWeight.bold)),
                        ],
                      ),
                      Text(
                        _selectedEditor!['specialty'],
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _navigateToOnlineEditors,
                  child: const Text('Change', style: TextStyle(color: Colors.purple, fontWeight: FontWeight.bold, fontSize: 12)),
                )
              ],
            ),
          ),
        ]
      ],
    );
  }

  void _navigateToOnlineEditors() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => OnlineEditorsScreen(
          categoryName: widget.categoryName,
          onSelectEditor: (editor) {
            setState(() {
              _selectedEditor = editor;
              _assignmentMode = 'CUSTOMER_CHOSEN';
            });
          },
        ),
      ),
    );
  }

  final TextEditingController _promoController = TextEditingController();
  int _discount = 0;
  String _promoMessage = '';
  bool _isValidatingPromo = false;

  Future<void> _validatePromoCode() async {
    if (_isValidatingPromo) return;
    final code = _promoController.text.trim();
    if (code.isEmpty) return;

    setState(() => _isValidatingPromo = true);
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/promos/validate'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'code': code}),
      );

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (!mounted) return;
        if (data['valid'] == true) {
          final disc = (data['discountAmount'] as num).toInt();
          setState(() {
            _discount = disc;
            _finalPrice = _isVideoUploaded ? _calculateAdminPrice(_videoDuration) : max(1, _minPrice - disc);
            _promoMessage = data['message'] ?? 'Promo Applied!';
          });
          _scheduleSaveDraft();
          _showToast(_promoMessage);
        } else {
          _showToast(data['message'] ?? 'Invalid Promo', isError: true);
        }
      } else {
        if (mounted) _showToast('Could not validate promo code.', isError: true);
      }
    } catch (e) {
      if (mounted) _showToast(AuthHttp.friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _isValidatingPromo = false);
    }
  }
  bool _isSubmittingOrder = false;

  Future<void> _fetchWalletBalance() async {
    try {
      const storage = FlutterSecureStorage();
      final email = await storage.read(key: 'user_email') ?? '';
      if (email.isEmpty) return;
      final res = await AuthHttp
          .get(Uri.parse('${ApiConfig.baseUrl}/api/wallet/user/${Uri.encodeComponent(email)}'))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode == 200 && mounted) {
        final data = jsonDecode(res.body);
        setState(() {
          _walletBalance = (data['balance'] is num) ? (data['balance'] as num).toDouble() : 0.0;
          _walletLoaded = true;
        });
      }
    } catch (_) {}
  }

  Future<bool> _showAddMoneyCheckoutModal({required int neededAmount}) async {
    final int exactAmt = max(1, neededAmount);
    final amtCtrl = TextEditingController(text: '$exactAmt');
    String method = 'UPI Instant';
    bool adding = false;
    bool toppedUp = false;

    final List<int> quickOptions = {
      exactAmt,
      if (exactAmt < 100) 100,
      if (exactAmt < 250) 250,
      if (exactAmt < 500) 500,
    }.toList();

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(26))),
      builder: (ctx) => StatefulBuilder(
        builder: (_, setModalState) {
          final parsedAmt = int.tryParse(amtCtrl.text.trim()) ?? exactAmt;
          final displayPay = max(1, parsedAmt);
          return Padding(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF0F172A).withValues(alpha: 0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(Icons.shield_rounded, color: Colors.white, size: 22),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Complete Escrow Payment',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: Color(0xFF0F172A)),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Held safely with EditGo until you Approve final video',
                              style: TextStyle(fontSize: 11.5, color: Color(0xFF64748B), fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1F2),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFFECDD3)),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Order Total', style: TextStyle(color: Color(0xFF475569), fontSize: 12.5, fontWeight: FontWeight.w600)),
                            Text('₹$_finalPrice', style: const TextStyle(color: Color(0xFF0F172A), fontSize: 13.5, fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Wallet Balance Used', style: TextStyle(color: Color(0xFF475569), fontSize: 12.5, fontWeight: FontWeight.w600)),
                            Text('- ₹${_walletBalance.toInt()}', style: const TextStyle(color: Color(0xFF15803D), fontSize: 13, fontWeight: FontWeight.w800)),
                          ],
                        ),
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Divider(height: 1, color: Color(0xFFFECDD3)),
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Payable Now', style: TextStyle(color: Color(0xFF0F172A), fontSize: 14, fontWeight: FontWeight.w900)),
                            Text('₹$exactAmt', style: const TextStyle(color: Color(0xFF0F172A), fontSize: 18, fontWeight: FontWeight.w900)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Select Exact Pay or Optional Extra Wallet Load',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: quickOptions.map((amt) {
                      final isExact = amt == exactAmt;
                      final isSelected = parsedAmt == amt;
                      return ChoiceChip(
                        label: Text(
                          isExact ? 'Exact ₹$amt' : '+₹$amt Wallet',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12,
                            color: isSelected ? Colors.white : (isExact ? const Color(0xFFBE123C) : const Color(0xFF475569)),
                          ),
                        ),
                        selected: isSelected,
                        selectedColor: const Color(0xFF0F172A),
                        backgroundColor: isExact ? const Color(0xFFFFF1F2) : const Color(0xFFF8FAFC),
                        side: BorderSide(
                          color: isSelected ? const Color(0xFF0F172A) : (isExact ? const Color(0xFFFDA4AF) : const Color(0xFFE2E8F0)),
                        ),
                        onSelected: (_) => setModalState(() => amtCtrl.text = '$amt'),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text('Amount (₹)', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                  const SizedBox(height: 6),
                  TextField(
                    controller: amtCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setModalState(() {}),
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                    decoration: InputDecoration(
                      prefixText: '₹ ',
                      prefixStyle: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: Color(0xFF0F172A)),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFF0F172A), width: 1.5)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('Payment Method', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF475569))),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<String>(
                    initialValue: method,
                    decoration: InputDecoration(
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'UPI Instant', child: Text('UPI Instant (GPay / PhonePe)')),
                      DropdownMenuItem(value: 'Debit / Credit Card', child: Text('Debit / Credit Card')),
                      DropdownMenuItem(value: 'NetBanking', child: Text('NetBanking')),
                    ],
                    onChanged: (v) {
                      if (v != null) setModalState(() => method = v);
                    },
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: adding
                          ? null
                          : const LinearGradient(
                              colors: [Color(0xFFF43F5E), Color(0xFFE11D48)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                      color: adding ? const Color(0xFFE2E8F0) : null,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: adding
                          ? null
                          : [
                              BoxShadow(
                                color: const Color(0xFF0F172A).withValues(alpha: 0.32),
                                blurRadius: 12,
                                offset: const Offset(0, 5),
                              ),
                            ],
                    ),
                    child: ElevatedButton.icon(
                      onPressed: adding
                          ? null
                          : () async {
                              final amt = double.tryParse(amtCtrl.text.trim()) ?? 0.0;
                              if (amt < exactAmt) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: const Color(0xFFDC2626),
                                    content: Text('Minimum payable amount for this order is ₹$exactAmt.'),
                                  ),
                                );
                                return;
                              }
                              setModalState(() => adding = true);
                              try {
                                const storage = FlutterSecureStorage();
                                final email = await storage.read(key: 'user_email') ?? '';
                                final res = await AuthHttp.post(
                                  Uri.parse('${ApiConfig.baseUrl}/api/wallet/topup'),
                                  headers: {'Content-Type': 'application/json'},
                                  body: jsonEncode({'email': email, 'amount': amt, 'method': method}),
                                );
                                if (res.statusCode == 200) {
                                  final data = jsonDecode(res.body);
                                  if (mounted) {
                                    setState(() {
                                      _walletBalance = (data['balance'] is num) ? (data['balance'] as num).toDouble() : (_walletBalance + amt);
                                      _walletLoaded = true;
                                    });
                                  }
                                  toppedUp = true;
                                  if (ctx.mounted) Navigator.pop(ctx);
                                } else {
                                  setModalState(() => adding = false);
                                }
                              } catch (_) {
                                setModalState(() => adding = false);
                              }
                            },
                      icon: const Icon(Icons.lock_rounded, size: 18, color: Colors.white),
                      label: Text(
                        adding ? 'Securing Payment...' : 'Pay ₹$displayPay & Place Order',
                        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Colors.white),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    return toppedUp;
  }

  Future<void> _handlePlaceOrder({bool fromTopUpRetry = false}) async {
    if (_isSubmittingOrder && !fromTopUpRetry) return;
    setState(() => _isSubmittingOrder = true);

    if (_walletLoaded && _walletBalance < _finalPrice && !fromTopUpRetry) {
      final shortfall = max(1, (_finalPrice - _walletBalance).ceil());
      final topped = await _showAddMoneyCheckoutModal(neededAmount: shortfall);
      if (topped && mounted && _walletBalance >= _finalPrice) {
        await _handlePlaceOrder(fromTopUpRetry: true);
      } else if (mounted) {
        setState(() => _isSubmittingOrder = false);
      }
      return;
    }

    final navigator = Navigator.of(context);
    _showToast('Holding ₹$_finalPrice in EditGo Escrow...', icon: Icons.shield_rounded);

    try {
      const storage = FlutterSecureStorage();
      final customerName = await storage.read(key: 'user_name') ?? 'Client';
      final customerEmail = await storage.read(key: 'user_email') ?? '';
      final response = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/orders'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'customerName': customerName,
          'customerEmail': customerEmail,
          'categoryName': widget.categoryName,
          'videoDurationSeconds': _videoDuration,
          'totalPrice': _finalPrice.toDouble(),
          'estimatedDeliveryMinutes': _etaMins,
          'instructions': _instructionsController.text.trim().isNotEmpty
              ? _instructionsController.text.trim()
              : (_voiceInstructionUrl != null && _voiceInstructionUrl!.isNotEmpty
                  ? 'Client attached a ${_voiceDurationSeconds}s voice instruction.'
                  : 'Fast transitions, kinetic typography captions, upbeat lo-fi bgm.'),
          'voiceInstructionUrl': _voiceInstructionUrl ?? '',
          'voiceInstructionDurationSeconds': _voiceDurationSeconds,
          'referenceUrl': _isRefUploaded && _refStoredFilename != null
              ? '${ApiConfig.baseUrl}/api/media/download/$_refStoredFilename'
              : _referenceLinkController.text.trim(),
          'mainVideoFilename': _uploadedFilename != null ? _uploadedFilename! : 'reel.mp4',
          'assignmentType': _assignmentMode,
          'assignedEditorName': _assignmentMode == 'CUSTOMER_CHOSEN' && _selectedEditor != null ? _selectedEditor!['name'] : null,
          'assignedEditorAvatar': _assignmentMode == 'CUSTOMER_CHOSEN' && _selectedEditor != null ? (_selectedEditor!['avatar'] ?? '') : '',
        }),
      );

      if (response.statusCode == 200) {
        final orderData = jsonDecode(response.body);
        await _clearSavedDraft();
        if (mounted) {
          setState(() {
            _walletBalance = max(0.0, _walletBalance - _finalPrice);
          });
          _showToast('₹$_finalPrice held safely in EditGo Escrow!', icon: Icons.verified_user_rounded);
          final ordNum = (orderData['orderNumber'] ?? '').toString();
          navigator.push(
            MaterialPageRoute(
              settings: RouteSettings(name: 'order-timeline/$ordNum'),
              builder: (context) => OrderTimelineScreen(orderData: orderData),
            ),
          );
        }
      } else if (response.statusCode == 402 && mounted) {
        final errData = jsonDecode(response.body);
        setState(() {
          _isSubmittingOrder = false;
          _walletBalance = (errData['walletBalance'] is num) ? (errData['walletBalance'] as num).toDouble() : _walletBalance;
          _walletLoaded = true;
        });
        final shortfall = (errData['shortfall'] is num) ? (errData['shortfall'] as num).ceil() : _finalPrice;
        final topped = await _showAddMoneyCheckoutModal(neededAmount: max(1, shortfall));
        if (topped && mounted && _walletBalance >= _finalPrice) {
          await _handlePlaceOrder(fromTopUpRetry: true);
        }
      } else {
        if (mounted) {
          _showToast('Order creation failed (HTTP ${response.statusCode})', isError: true);
        }
      }
    } catch (e) {
      if (mounted) {
        _showToast('Cannot connect to studio server.', isError: true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSubmittingOrder = false;
        });
      }
    }
  }
}