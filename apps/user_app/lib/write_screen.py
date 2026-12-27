import json
with open('lib/rapid_studio_screen.dart', 'w', encoding='utf-8') as f:
    f.write('''import 'dart:ui';
import 'package:flutter/material.dart';
import 'dart:async';
import 'dart:math';

class RapidStudioScreen extends StatefulWidget {
  final String categoryName;
  final int basePrice;

  const RapidStudioScreen({
    super.key,
    required this.categoryName,
    required this.basePrice,
  });

  @override
  State<RapidStudioScreen> createState() => _RapidStudioScreenState();
}

class _RapidStudioScreenState extends State<RapidStudioScreen> with TickerProviderStateMixin {
  bool _isUploading = false;
  bool _isVideoUploaded = false;
  double _uploadProgress = 0.0;
  
  // Dynamic Pricing & ETA
  int _videoDuration = 0; // seconds
  int _finalPrice = 0;
  int _etaMins = 15;

  late AnimationController _waveformController;

  @override
  void initState() {
    super.initState();
    _finalPrice = widget.basePrice;
    _waveformController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _waveformController.dispose();
    super.dispose();
  }

  void _simulateUpload() {
    setState(() {
      _isUploading = true;
      _uploadProgress = 0.0;
    });

    Timer.periodic(const Duration(milliseconds: 100), (timer) {
      setState(() {
        _uploadProgress += 0.02;
        if (_uploadProgress >= 1.0) {
          timer.cancel();
          _isUploading = false;
          _isVideoUploaded = true;
          // Randomize duration between 15 and 180 seconds for demo
          _videoDuration = Random().nextInt(165) + 15; 
          // Smart pricing: base + 2 rupees per second
          _finalPrice = widget.basePrice + (_videoDuration * 2);
          // ETA: base 15m + 1m per 10 seconds of video
          _etaMins = 15 + (_videoDuration ~/ 10);
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F7FA), // Light greyish blue background like modern ecommerce
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 1,
        shadowColor: Colors.black12,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.black87),
        title: Column(
          children: [
            const Text(
              'Rapid Studio',
              style: TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            Text(
              widget.categoryName,
              style: const TextStyle(
                color: Colors.orange,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildStep(1, 'Upload Main Video'),
              _buildUploadDropzone(),
              
              const SizedBox(height: 24),
              _buildStep(2, 'Reference Video (Optional)'),
              _buildSecondaryUpload(),

              const SizedBox(height: 24),
              _buildStep(3, 'Editing Instructions'),
              _buildInstructions(),

              const SizedBox(height: 24),
              _buildStep(4, 'Promo Code'),
              _buildPromoCode(),
            ],
          ),
        ),
      ),
      // Solid Bottom Navigation Bar for Price and Checkout (Amazon/Flipkart style)
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black12,
              blurRadius: 10,
              offset: Offset(0, -2),
            )
          ],
        ),
        child: SafeArea(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total Price', style: TextStyle(color: Colors.black54, fontSize: 12)),
                  Row(
                    children: [
                      Text('\u20B9', style: const TextStyle(color: Colors.black87, fontSize: 24, fontWeight: FontWeight.bold)),
                      if (_isVideoUploaded) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.orange.shade50,
                            border: Border.all(color: Colors.orange.shade200),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text('~m ETA', style: TextStyle(color: Colors.orange.shade700, fontSize: 10, fontWeight: FontWeight.bold)),
                        )
                      ]
                    ]
                  )
                ],
              ),
              ElevatedButton(
                onPressed: _isVideoUploaded ? () {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Processing Order...')));
                } : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade600,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  elevation: 0,
                ),
                child: const Text('Place Order', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              )
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep(int number, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: Colors.orange.shade100,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Text(
                number.toString(),
                style: TextStyle(color: Colors.orange.shade800, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            title,
            style: const TextStyle(color: Colors.black87, fontSize: 16, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }

  Widget _buildUploadDropzone() {
    return GestureDetector(
      onTap: _isUploading || _isVideoUploaded ? null : _simulateUpload,
      child: Container(
        height: 180,
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: _isVideoUploaded ? Colors.green : Colors.grey.shade300,
            width: 2,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 4,
              offset: const Offset(0, 2),
            )
          ],
        ),
        child: _isUploading
            ? _buildUploadingState()
            : _isVideoUploaded
                ? _buildUploadedState()
                : _buildEmptyState(),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.orange.shade50,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.cloud_upload, size: 40, color: Colors.orange.shade600),
        ),
        const SizedBox(height: 16),
        const Text('Tap to Upload Main Video', style: TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 16)),
        const SizedBox(height: 8),
        const Text('Smart Pricing based on video length', style: TextStyle(color: Colors.black54, fontSize: 13)),
      ],
    );
  }

  Widget _buildUploadingState() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CircularProgressIndicator(value: _uploadProgress, color: Colors.orange.shade600),
        const SizedBox(height: 16),
        Text('Analyzing Video... %', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.w600)),
      ],
    );
  }

  Widget _buildUploadedState() {
    return Stack(
      children: [
        Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.check_circle, size: 56, color: Colors.green),
              const SizedBox(height: 12),
              Text('Video Length: s', style: const TextStyle(color: Colors.black87, fontWeight: FontWeight.bold, fontSize: 18)),
              const SizedBox(height: 4),
              const Text('Successfully Analyzed', style: TextStyle(color: Colors.black54, fontSize: 14)),
            ],
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            icon: const Icon(Icons.close, color: Colors.black54),
            onPressed: () {
              setState(() {
                _isVideoUploaded = false;
                _finalPrice = widget.basePrice;
              });
            },
          ),
        )
      ],
    );
  }

  Widget _buildSecondaryUpload() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        children: [
          Icon(Icons.link, color: Colors.grey.shade500),
          const SizedBox(width: 12),
          const Expanded(
            child: TextField(
              style: TextStyle(color: Colors.black87),
              decoration: InputDecoration(
                hintText: 'Paste Instagram/YouTube Link',
                hintStyle: TextStyle(color: Colors.black38),
                border: InputBorder.none,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInstructions() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(16),
            child: TextField(
              maxLines: 3,
              style: TextStyle(color: Colors.black87),
              decoration: InputDecoration(
                hintText: 'Describe how you want it edited (e.g. "Add fast transitions, captions like Hormozi, upbeat music")',
                hintStyle: TextStyle(color: Colors.black38, fontSize: 14),
                border: InputBorder.none,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: Colors.grey.shade200)),
              color: Colors.orange.shade50.withOpacity(0.5),
            ),
            child: Row(
              children: [
                Icon(Icons.mic, color: Colors.orange.shade700, size: 20),
                const SizedBox(width: 8),
                Text('Or record Voice Note', style: TextStyle(color: Colors.orange.shade700, fontSize: 13, fontWeight: FontWeight.bold)),
                const Spacer(),
                AnimatedBuilder(
                  animation: _waveformController,
                  builder: (context, child) {
                    return Row(
                      children: List.generate(5, (index) {
                        return Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          width: 3,
                          height: 10 + (sin((_waveformController.value * 2 * pi) + index) * 5),
                          color: Colors.orange.shade400,
                        );
                      }),
                    );
                  }
                )
              ],
            ),
          )
        ],
      ),
    );
  }

  Widget _buildPromoCode() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Row(
        children: [
          Icon(Icons.local_offer_outlined, color: Colors.grey.shade500, size: 18),
          const SizedBox(width: 12),
          const Expanded(
            child: TextField(
              style: TextStyle(color: Colors.black87),
              decoration: InputDecoration(
                hintText: 'Enter Promo Code',
                hintStyle: TextStyle(color: Colors.black38, fontSize: 14),
                border: InputBorder.none,
              ),
            ),
          ),
          TextButton(
            onPressed: () {},
            child: Text('APPLY', style: TextStyle(color: Colors.orange.shade700, fontWeight: FontWeight.bold)),
          )
        ],
      ),
    );
  }
}
''')
