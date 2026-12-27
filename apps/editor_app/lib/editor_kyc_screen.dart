import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'editor_auth_screen.dart';
import 'player/video_player_widget.dart';
import 'session/session_storage.dart';
import 'upload/web_upload_helper.dart';
import 'config/api_config.dart';
import 'services/auth_http.dart';

class EditorKycScreen extends StatefulWidget {
  final String editorName;
  final String editorEmail;
  final bool embeddedGate;
  final VoidCallback? onApprovedOrUpdated;

  const EditorKycScreen({
    super.key,
    required this.editorName,
    this.editorEmail = '',
    this.embeddedGate = false,
    this.onApprovedOrUpdated,
  });

  @override
  State<EditorKycScreen> createState() => _EditorKycScreenState();
}

class _EditorKycScreenState extends State<EditorKycScreen> {
  static const _canvasBg = Color(0xFFF6F1EC);
  static const _cardBg = Color(0xFFFFFDF9);
  static const _border = Color(0xFFE7DFD8);
  static const _ink = Color(0xFF1F1619);
  static const _muted = Color(0xFF5C4D52);
  static const _accent = Color(0xFF881337);

  bool _isLoading = true;
  bool _isUploadingPhoto = false;
  bool _isUploadingAadhaar = false;
  bool _isUploadingCert = false;
  bool _isUploadingVideo = false;
  bool _isSubmitting = false;

  String _kycStatus = 'NOT_SUBMITTED';
  String _rejectionReason = '';
  bool _isCertified = false;
  String? _profilePhotoUrl;
  String? _aadhaarDocUrl;
  String? _certificateDocUrl;
  List<String> _portfolioVideos = [];
  String? _loadError;

  @override
  void initState() {
    super.initState();
    _loadKycStatus();
  }

  String _resolveMediaUrl(String? raw) {
    final val = (raw ?? '').trim();
    if (val.isEmpty) return '';
    if (val.startsWith('http')) return val;
    return '${ApiConfig.baseUrl}$val';
  }

  bool _isPdfUrl(String url) => url.toLowerCase().endsWith('.pdf');

  Future<void> _loadKycStatus() async {
    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }
    try {
      final res = await http
          .get(Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}'))
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final status = (data['kycStatus'] ?? 'NOT_SUBMITTED').toString();
        setState(() {
          _kycStatus = status;
          _rejectionReason = (data['kycRejectionReason'] ?? '').toString();
          _isCertified = data['isCertified'] == true;
          _profilePhotoUrl = _nullIfEmpty(data['profilePhotoUrl'] ?? data['avatar']);
          _aadhaarDocUrl = _nullIfEmpty(data['aadhaarDocUrl']);
          _certificateDocUrl = _nullIfEmpty(data['certificateDocUrl']);
          final rawVids = data['portfolioVideoUrls'];
          _portfolioVideos = rawVids is List
              ? rawVids.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
              : [];
          _isLoading = false;
        });
        if (status == 'APPROVED') {
          widget.onApprovedOrUpdated?.call();
        }
      } else {
        setState(() {
          _isLoading = false;
          _loadError = 'Could not load KYC details (HTTP ${res.statusCode})';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _loadError = 'Cannot connect to backend (localhost:8080).';
        });
      }
    }
  }

  String? _nullIfEmpty(dynamic raw) {
    final s = (raw ?? '').toString().trim();
    return s.isEmpty ? null : s;
  }

  Future<void> _pickPhoto() async {
    if (_isUploadingPhoto) return;
    setState(() => _isUploadingPhoto = true);
    final uploaded = await WebUploadHelper.pickAndUploadFile(accept: 'image/*,.png,.jpg,.jpeg,.webp');
    if (!mounted) return;
    setState(() {
      _isUploadingPhoto = false;
      if (uploaded != null && uploaded['imageUrl'] != null) {
        _profilePhotoUrl = uploaded['imageUrl'].toString();
      }
    });
  }

  Future<void> _pickAadhaar() async {
    if (_isUploadingAadhaar) return;
    setState(() => _isUploadingAadhaar = true);
    final uploaded = await WebUploadHelper.pickAndUploadFile(accept: 'image/*,.pdf,.png,.jpg,.jpeg');
    if (!mounted) return;
    setState(() {
      _isUploadingAadhaar = false;
      if (uploaded != null && uploaded['imageUrl'] != null) {
        _aadhaarDocUrl = uploaded['imageUrl'].toString();
      }
    });
  }

  Future<void> _pickCertificate() async {
    if (_isUploadingCert) return;
    setState(() => _isUploadingCert = true);
    final uploaded = await WebUploadHelper.pickAndUploadFile(accept: 'image/*,.pdf,.png,.jpg,.jpeg');
    if (!mounted) return;
    setState(() {
      _isUploadingCert = false;
      if (uploaded != null && uploaded['imageUrl'] != null) {
        _certificateDocUrl = uploaded['imageUrl'].toString();
      }
    });
  }

  Future<void> _pickSampleVideo() async {
    if (_isUploadingVideo) return;
    setState(() => _isUploadingVideo = true);
    final uploaded = await WebUploadHelper.pickAndUploadVideo();
    if (!mounted) return;
    setState(() {
      _isUploadingVideo = false;
      if (uploaded != null && uploaded['streamUrl'] != null) {
        _portfolioVideos.add(uploaded['streamUrl'].toString());
      }
    });
  }

  void _previewVideo(String rawUrl, int index) {
    final fullUrl = _resolveMediaUrl(rawUrl);
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF14100E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      'Sample Edit #${index + 1}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                LiveVideoPlayerWidget(videoUrl: fullUrl, height: 260),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _submitKyc() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_profilePhotoUrl == null || _profilePhotoUrl!.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(backgroundColor: Colors.redAccent, content: Text('Please upload your Profile Photo first.')),
      );
      return;
    }
    if (_aadhaarDocUrl == null || _aadhaarDocUrl!.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(backgroundColor: Colors.redAccent, content: Text('Please upload your Aadhaar Card document.')),
      );
      return;
    }
    if (_portfolioVideos.length < 5) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: Colors.redAccent,
          content: Text('Please upload all 5 sample edited videos (${_portfolioVideos.length}/5 uploaded).'),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final res = await AuthHttp.post(
        Uri.parse('${ApiConfig.baseUrl}/api/editors/name/${Uri.encodeComponent(widget.editorName)}/kyc'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'profilePhotoUrl': _profilePhotoUrl,
          'aadhaarDocUrl': _aadhaarDocUrl,
          'certificateDocUrl': _certificateDocUrl ?? '',
          'portfolioVideoUrls': _portfolioVideos,
        }),
      );
      if (!mounted) return;
      final body = jsonDecode(res.body);
      setState(() => _isSubmitting = false);
      if (res.statusCode == 200) {
        setState(() {
          _kycStatus = (body['kycStatus'] ?? 'PENDING').toString();
          _rejectionReason = '';
        });
        widget.onApprovedOrUpdated?.call();
        messenger.showSnackBar(
          const SnackBar(
            backgroundColor: Color(0xFF15803D),
            content: Text('KYC submitted! Waiting for Admin verification & approval.'),
          ),
        );
      } else {
        messenger.showSnackBar(
          SnackBar(backgroundColor: Colors.redAccent, content: Text((body['message'] ?? 'Submission failed').toString())),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        messenger.showSnackBar(
          const SnackBar(backgroundColor: Colors.redAccent, content: Text('Failed to submit KYC to server.')),
        );
      }
    }
  }

  Future<void> _logout() async {
    await EditorSessionStorage.clearAll();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const EditorAuthScreen()),
      (_) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPending = _kycStatus == 'PENDING';
    final isApproved = _kycStatus == 'APPROVED';
    final isRejected = _kycStatus == 'REJECTED';
    final canEdit = !isPending;

    final int completedSteps = (_profilePhotoUrl != null ? 1 : 0) +
        (_aadhaarDocUrl != null ? 1 : 0) +
        (_portfolioVideos.length >= 5 ? 1 : 0);

    return Scaffold(
      backgroundColor: _canvasBg,
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(68),
        child: Container(
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF5B122F), _accent],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: const BorderRadius.vertical(bottom: Radius.circular(20)),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF5B122F).withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  if (!widget.embeddedGate)
                    IconButton(
                      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                      onPressed: () => Navigator.pop(context),
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.only(left: 6, right: 8),
                      child: Icon(Icons.verified_user_rounded, color: Color(0xFFFDA4AF), size: 22),
                    ),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Partner KYC & Portfolio',
                          style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
                        ),
                        Text(
                          '${widget.editorName} • Verification Onboarding',
                          style: const TextStyle(color: Color(0xFFFFE4E6), fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh KYC Status',
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white),
                    onPressed: _loadKycStatus,
                  ),
                  if (widget.embeddedGate)
                    IconButton(
                      tooltip: 'Logout',
                      icon: const Icon(Icons.logout_rounded, color: Colors.white70),
                      onPressed: _logout,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: _accent))
          : RefreshIndicator(
              color: _accent,
              onRefresh: _loadKycStatus,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 36),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_loadError != null)
                          Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEE2E2),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: const Color(0xFFFCA5A5)),
                            ),
                            child: Text(_loadError!, style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 12)),
                          ),

                        // Status Banner
                        _buildStatusCard(isPending: isPending, isApproved: isApproved, isRejected: isRejected, completedSteps: completedSteps),
                        const SizedBox(height: 16),

                        // Step 1: Profile Photo / Selfie
                        _buildSectionCard(
                          stepNum: '1',
                          title: 'Profile Photo / Selfie',
                          subtitle: 'Required • Clear face photo shown to clients on User Dashboard.',
                          isRequired: true,
                          isCompleted: _profilePhotoUrl != null,
                          child: Row(
                            children: [
                              Container(
                                width: 68,
                                height: 68,
                                decoration: BoxDecoration(
                                  color: _canvasBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: _border, width: 1.5),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: _profilePhotoUrl != null
                                    ? Image.network(
                                        _resolveMediaUrl(_profilePhotoUrl),
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => const Icon(Icons.person_rounded, size: 32, color: _accent),
                                      )
                                    : const Icon(Icons.person_add_alt_1_rounded, size: 30, color: _muted),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _profilePhotoUrl != null ? 'Photo uploaded & ready' : 'No photo uploaded yet',
                                      style: const TextStyle(color: _ink, fontSize: 13, fontWeight: FontWeight.w800),
                                    ),
                                    const SizedBox(height: 4),
                                    const Text(
                                      'JPG / PNG headshot',
                                      style: TextStyle(color: _muted, fontSize: 11.5),
                                    ),
                                  ],
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: (canEdit && !_isUploadingPhoto) ? _pickPhoto : null,
                                icon: _isUploadingPhoto
                                    ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : Icon(_profilePhotoUrl != null ? Icons.swap_horiz_rounded : Icons.upload_rounded, size: 16),
                                label: Text(_profilePhotoUrl != null ? 'Change' : 'Upload', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _accent,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Step 2: Aadhaar Card Upload
                        _buildSectionCard(
                          stepNum: '2',
                          title: 'Aadhaar Card Verification',
                          subtitle: 'Required • Upload Aadhaar Card image or PDF for Admin KYC verification.',
                          isRequired: true,
                          isCompleted: _aadhaarDocUrl != null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_aadhaarDocUrl != null) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  decoration: BoxDecoration(
                                    color: _canvasBg,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: _border),
                                  ),
                                  child: _isPdfUrl(_aadhaarDocUrl!)
                                      ? const Row(
                                          children: [
                                            Icon(Icons.picture_as_pdf_rounded, color: _accent, size: 28),
                                            SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'Aadhaar PDF Uploaded Successfully',
                                                style: TextStyle(color: _ink, fontWeight: FontWeight.w700, fontSize: 12.5),
                                              ),
                                            ),
                                          ],
                                        )
                                      : ClipRRect(
                                          borderRadius: BorderRadius.circular(10),
                                          child: Image.network(
                                            _resolveMediaUrl(_aadhaarDocUrl),
                                            height: 140,
                                            width: double.infinity,
                                            fit: BoxFit.contain,
                                            errorBuilder: (_, _, _) => const Text('Aadhaar image uploaded', style: TextStyle(color: _ink)),
                                          ),
                                        ),
                                ),
                              ],
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: (canEdit && !_isUploadingAadhaar) ? _pickAadhaar : null,
                                  icon: _isUploadingAadhaar
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: _accent))
                                      : const Icon(Icons.badge_rounded, size: 18),
                                  label: Text(
                                    _aadhaarDocUrl != null ? 'Replace Aadhaar Card' : 'Upload Aadhaar Card (JPG/PNG/PDF)',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: _accent,
                                    side: const BorderSide(color: _accent),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Step 3: Optional Editor Certificate -> Certified Editor Badge
                        _buildSectionCard(
                          stepNum: '3',
                          title: 'Editor Certificate (Optional)',
                          subtitle: 'Optional • Have an editing certificate or studio credential? Upload to earn the Certified Editor badge after Admin review.',
                          isRequired: false,
                          isCompleted: _certificateDocUrl != null,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (_certificateDocUrl != null) ...[
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(10),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: const Color(0xFFFDE68A)),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.workspace_premium_rounded, color: Color(0xFFB45309), size: 26),
                                      const SizedBox(width: 10),
                                      const Expanded(
                                        child: Text(
                                          'Certificate Attached (Eligible for Certified Editor Badge)',
                                          style: TextStyle(color: Color(0xFF92400E), fontWeight: FontWeight.w700, fontSize: 12),
                                        ),
                                      ),
                                      if (canEdit)
                                        IconButton(
                                          tooltip: 'Remove Certificate',
                                          icon: const Icon(Icons.close_rounded, size: 18, color: Color(0xFF92400E)),
                                          onPressed: () => setState(() => _certificateDocUrl = null),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: (canEdit && !_isUploadingCert) ? _pickCertificate : null,
                                  icon: _isUploadingCert
                                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFB45309)))
                                      : const Icon(Icons.workspace_premium_rounded, size: 18),
                                  label: Text(
                                    _certificateDocUrl != null ? 'Replace Certificate (Optional)' : 'Upload Editor Certificate (Optional)',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF92400E),
                                    side: const BorderSide(color: Color(0xFFD97706)),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Step 4: 5 Edited Sample Videos
                        _buildSectionCard(
                          stepNum: '4',
                          title: '5 Edited Sample Videos (${_portfolioVideos.length}/5)',
                          subtitle: 'Required • Upload 5 real edited videos showcasing your skills. Admin & Clients will preview these.',
                          isRequired: true,
                          isCompleted: _portfolioVideos.length >= 5,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (_portfolioVideos.isNotEmpty) ...[
                                ...List.generate(_portfolioVideos.length, (i) {
                                  final vUrl = _portfolioVideos[i];
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: _canvasBg,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: _border),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(Icons.play_circle_fill_rounded, color: _accent, size: 22),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'Portfolio Edit #${i + 1}',
                                            style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 12.5),
                                          ),
                                        ),
                                        TextButton.icon(
                                          onPressed: () => _previewVideo(vUrl, i),
                                          icon: const Icon(Icons.play_arrow_rounded, size: 16),
                                          label: const Text('Play', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                                        ),
                                        if (canEdit)
                                          IconButton(
                                            tooltip: 'Remove video',
                                            icon: const Icon(Icons.delete_outline_rounded, size: 18, color: Colors.redAccent),
                                            onPressed: () => setState(() => _portfolioVideos.removeAt(i)),
                                          ),
                                      ],
                                    ),
                                  );
                                }),
                              ],
                              ElevatedButton.icon(
                                onPressed: (canEdit && !_isUploadingVideo) ? _pickSampleVideo : null,
                                icon: _isUploadingVideo
                                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                    : const Icon(Icons.video_library_rounded, size: 18),
                                label: Text(
                                  _portfolioVideos.length < 5
                                      ? 'Upload Sample Video (${_portfolioVideos.length}/5)'
                                      : 'Add Extra Sample Video (${_portfolioVideos.length} uploaded)',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _portfolioVideos.length >= 5 ? const Color(0xFF15803D) : const Color(0xFF5B122F),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        if (canEdit)
                          ElevatedButton.icon(
                            onPressed: _isSubmitting ? null : _submitKyc,
                            icon: _isSubmitting
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                                : const Icon(Icons.verified_user_rounded, size: 20),
                            label: Text(
                              isApproved ? 'Update KYC & Portfolio' : 'Submit KYC for Admin Verification →',
                              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w900),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              elevation: 4,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildStatusCard({
    required bool isPending,
    required bool isApproved,
    required bool isRejected,
    required int completedSteps,
  }) {
    final Color bg;
    final Color borderCol;
    final Color titleCol;
    final IconData icon;
    final String title;
    final String desc;

    if (isApproved) {
      bg = const Color(0xFFECFDF5);
      borderCol = const Color(0xFFA7F3D0);
      titleCol = const Color(0xFF065F46);
      icon = Icons.verified_rounded;
      title = _isCertified ? 'KYC Approved • Certified Editor Badge Active' : 'KYC Approved • Verified Pro Active';
      desc = 'Your profile photo, Aadhaar KYC, and ${_portfolioVideos.length} portfolio videos are live on the User Dashboard.';
    } else if (isPending) {
      bg = const Color(0xFFFFFBEB);
      borderCol = const Color(0xFFFDE68A);
      titleCol = const Color(0xFF92400E);
      icon = Icons.hourglass_top_rounded;
      title = 'KYC Submitted • Waiting for Admin Verification';
      desc = 'Admin is reviewing your Photo, Aadhaar Card, ${_certificateDocUrl != null ? "Certificate, " : ""}and ${_portfolioVideos.length} sample videos. Once approved, you will appear in the User Dashboard & can Go Online.';
    } else if (isRejected) {
      bg = const Color(0xFFFEF2F2);
      borderCol = const Color(0xFFFECACA);
      titleCol = const Color(0xFF991B1B);
      icon = Icons.error_outline_rounded;
      title = 'KYC Verification Rejected';
      desc = _rejectionReason.isNotEmpty
          ? 'Reason: $_rejectionReason\nPlease fix and resubmit below.'
          : 'Please review your documents & 5 sample videos and resubmit.';
    } else {
      bg = const Color(0xFFFFF1F2);
      borderCol = const Color(0xFFFECDD3);
      titleCol = _accent;
      icon = Icons.shield_outlined;
      title = 'Complete Partner KYC ($completedSteps / 3 Required Steps)';
      desc = 'Upload Profile Photo, Aadhaar Card, optional Editor Certificate, and 5 Edited Sample Videos to get verified by Admin.';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderCol, width: 1.5),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: titleCol, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(color: titleCol, fontSize: 14.5, fontWeight: FontWeight.w900)),
                const SizedBox(height: 4),
                Text(desc, style: TextStyle(color: titleCol.withValues(alpha: 0.9), fontSize: 12, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard({
    required String stepNum,
    required String title,
    required String subtitle,
    required bool isRequired,
    required bool isCompleted,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isCompleted ? const Color(0xFF86EFAC) : _border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF5B122F).withValues(alpha: 0.06),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 13,
                backgroundColor: isCompleted ? const Color(0xFF15803D) : _accent,
                child: isCompleted
                    ? const Icon(Icons.check, color: Colors.white, size: 15)
                    : Text(stepNum, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title, style: const TextStyle(color: _ink, fontSize: 14.5, fontWeight: FontWeight.w900)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: isRequired ? const Color(0xFFFFE4E6) : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  isRequired ? 'REQUIRED' : 'OPTIONAL',
                  style: TextStyle(
                    color: isRequired ? _accent : const Color(0xFF92400E),
                    fontSize: 9.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: _muted, fontSize: 11.5, height: 1.35)),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
