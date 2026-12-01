import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/theme.dart';

/// Full-featured camera scan viewfinder overlay with animated laser bar,
/// 260×260dp corner framing reticles, flashlight/camera flip controls, and
/// live `mobile_scanner` integration on supported mobile/macOS/web targets.
///
/// Supports headless test mode (`isTestMode = true`) and desktop simulation
/// environments without camera hardware.
class UcViewfinderScanner extends StatefulWidget {
  /// Callback when user dismisses the scanner.
  final VoidCallback onClose;

  /// Callback when a QR/Barcode payload is scanned.
  final ValueChanged<String> onScanned;

  /// Header title for the scanner screen.
  final String title;

  /// Optional instructional subtitle.
  final String? subtitle;

  /// Fallback payload emitted by test mode or simulated scan button.
  final String simulatedScanPayload;

  /// Static flag to disable infinite animations and live camera in widget tests.
  static bool isTestMode = false;

  const UcViewfinderScanner({
    super.key,
    required this.onClose,
    required this.onScanned,
    this.title = 'Scan Attendance QR',
    this.subtitle,
    this.simulatedScanPayload = '2023-1-60-042',
  });

  /// Extracts a normalized attendance token from JSON (`{"token": "..."}`)
  /// or raw `UNICAMPUS:...` / string QR payloads.
  static String extractAttendanceToken(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    if (trimmed.startsWith('{')) {
      try {
        final decoded = jsonDecode(trimmed);
        if (decoded is Map) {
          for (final key in const ['token', 'pin', 'id']) {
            final value = decoded[key];
            if (value != null) {
              final candidate = value.toString().trim();
              if (candidate.isNotEmpty) {
                return candidate;
              }
            }
          }
        }
      } catch (_) {
        // Fall back to trimmed payload on invalid JSON.
      }
    }
    return trimmed;
  }

  @override
  State<UcViewfinderScanner> createState() => _UcViewfinderScannerState();
}

class _UcViewfinderScannerState extends State<UcViewfinderScanner>
    with TickerProviderStateMixin {
  late final AnimationController _laserController;
  late final AnimationController _pulseController;
  late final Animation<double> _laserAnimation;
  late final Animation<double> _pulseAnimation;

  MobileScannerController? _scannerController;
  bool _isTorchOn = false;
  bool _isProcessingScan = false;
  String? _lastDetectedRaw;
  DateTime? _lastDetectedAt;
  String? _recentScannedPayload;
  Timer? _toastDismissTimer;

  static const double _viewfinderSize = 260.0;

  bool get _useHardwareCamera =>
      !UcViewfinderScanner.isTestMode &&
      (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  void initState() {
    super.initState();

    _laserController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );

    _laserAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _laserController, curve: Curves.easeInOut),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );

    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    if (_useHardwareCamera) {
      _scannerController = MobileScannerController(
        detectionSpeed: DetectionSpeed.noDuplicates,
        facing: CameraFacing.back,
      );
    }

    // Only start infinite repeating animations outside of widget test mode
    // to prevent tester.pumpAndSettle() timeouts.
    if (!UcViewfinderScanner.isTestMode) {
      _laserController.repeat(reverse: true);
      _pulseController.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _toastDismissTimer?.cancel();
    _scannerController?.dispose();
    _laserController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  void _handleBarcodeCapture(BarcodeCapture capture) {
    if (_isProcessingScan) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue ?? barcode.displayValue;
      if (raw == null || raw.trim().isEmpty) continue;

      final token = UcViewfinderScanner.extractAttendanceToken(raw);
      if (token.isEmpty) continue;

      final now = DateTime.now();
      if (_lastDetectedRaw == token &&
          _lastDetectedAt != null &&
          now.difference(_lastDetectedAt!) < const Duration(seconds: 3)) {
        return;
      }

      _isProcessingScan = true;
      _lastDetectedRaw = token;
      _lastDetectedAt = now;
      _triggerScan(token);
      Future<void>.delayed(const Duration(milliseconds: 1200), () {
        _isProcessingScan = false;
      });
      break;
    }
  }

  void _triggerScan(String payload) {
    AppHaptics.success();
    setState(() {
      _recentScannedPayload = payload;
    });

    widget.onScanned(payload);

    _toastDismissTimer?.cancel();
    _toastDismissTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) {
        setState(() {
          _recentScannedPayload = null;
        });
      }
    });
  }

  Future<void> _toggleTorch() async {
    AppHaptics.light();
    final ctrl = _scannerController;
    if (ctrl != null) {
      try {
        await ctrl.toggleTorch();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _isTorchOn = !_isTorchOn;
    });
  }

  Future<void> _switchCamera() async {
    AppHaptics.light();
    final ctrl = _scannerController;
    if (ctrl == null) return;
    try {
      await ctrl.switchCamera();
    } catch (_) {}
  }

  Widget _buildCameraErrorFallback(
    BuildContext context,
    MobileScannerException error,
  ) {
    final colors = context.appColors;
    return Container(
      color: const Color(0xFF0D0D14),
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 340),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF15151D),
            borderRadius: BorderRadius.circular(AppRadius.lg),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.videocam_off_outlined, color: colors.warning, size: 36),
              const SizedBox(height: 12),
              const Text(
                'Camera Unavailable',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                error.errorDetails?.message ??
                    'Grant camera permission or use manual fallback below.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () {
                  _scannerController?.start();
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: BorderSide(color: colors.brand),
                ),
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Retry Camera'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final viewfinderSize = math.min(
              _viewfinderSize,
              math.max(140.0, constraints.maxHeight * 0.45),
            );

            return Stack(
              children: [
                // Camera Viewport (Live MobileScanner on supported hardware, dark simulator otherwise)
                Positioned.fill(
                  child: _useHardwareCamera && _scannerController != null
                      ? MobileScanner(
                          controller: _scannerController,
                          onDetect: _handleBarcodeCapture,
                          errorBuilder: _buildCameraErrorFallback,
                        )
                      : Container(
                          color: _isTorchOn
                              ? const Color(0xFF1E1E28)
                              : const Color(0xFF0D0D14),
                          child: Center(
                            child: Opacity(
                              opacity: 0.05,
                              child: Icon(
                                Icons.qr_code_2,
                                size: viewfinderSize * 0.85,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                ),

                // Top Control Bar
                Positioned(
                  top: 12,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: [
                      // Close Button (48x48 tap target)
                      IconButton(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        icon: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 24,
                        ),
                        tooltip: 'Close Scanner',
                        onPressed: widget.onClose,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (_useHardwareCamera)
                        IconButton(
                          constraints: const BoxConstraints(
                            minWidth: 48,
                            minHeight: 48,
                          ),
                          icon: const Icon(
                            Icons.cameraswitch_outlined,
                            color: Colors.white70,
                            size: 22,
                          ),
                          tooltip: 'Flip Camera',
                          onPressed: _switchCamera,
                        ),
                      // Torch Toggle Button (48x48 tap target)
                      IconButton(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        icon: Icon(
                          _isTorchOn ? Icons.flash_on : Icons.flash_off,
                          color: _isTorchOn
                              ? const Color(0xFFFBBF24)
                              : Colors.white70,
                          size: 24,
                        ),
                        tooltip: 'Toggle Flashlight',
                        onPressed: _toggleTorch,
                      ),
                    ],
                  ),
                ),

                // Center Viewfinder with Corner Framing Reticles & Laser Scan Bar
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedBuilder(
                        animation:
                            Listenable.merge([_laserAnimation, _pulseAnimation]),
                        builder: (context, _) {
                          return SizedBox(
                            width: viewfinderSize,
                            height: viewfinderSize,
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                // Corner Framing Reticles
                                CustomPaint(
                                  size: Size(viewfinderSize, viewfinderSize),
                                  painter: _ReticlePainter(
                                    color: colors.brand,
                                    pulseScale: _pulseAnimation.value,
                                  ),
                                ),

                                // Animated Laser Line Bar
                                Positioned(
                                  top: (viewfinderSize - 20) *
                                          _laserAnimation.value +
                                      10,
                                  left: 12,
                                  right: 12,
                                  child: Container(
                                    height: 3.0,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(2),
                                      gradient: LinearGradient(
                                        colors: [
                                          colors.brand.withValues(alpha: 0.0),
                                          colors.brand,
                                          Colors.white,
                                          colors.brand,
                                          colors.brand.withValues(alpha: 0.0),
                                        ],
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: colors.brand
                                              .withValues(alpha: 0.7),
                                          blurRadius: 8.0,
                                          spreadRadius: 2.0,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                      // Instruction Hint
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(
                          widget.subtitle ??
                              'Align QR code within the frame to verify attendance',
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.white.withValues(alpha: 0.75),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Bottom Actions & Headless Simulation Trigger
                Positioned(
                  bottom: 20,
                  left: 20,
                  right: 20,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Auto-dismissing Verification Toast Banner
                      if (_recentScannedPayload != null)
                        AnimatedOpacity(
                          duration: const Duration(milliseconds: 250),
                          opacity: 1.0,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF15151D),
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(
                                color: colors.success.withValues(alpha: 0.5),
                                width: 1.0,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  blurRadius: 16,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: colors.successSoft,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.check_rounded,
                                    color: colors.success,
                                    size: 16,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    '✓ $_recentScannedPayload Marked Present',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                      // Simulated Scan Trigger (preserved for tests & desktop environments)
                      if (!_useHardwareCamera)
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: colors.brand,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                          ),
                          icon: const Icon(Icons.qr_code_scanner, size: 20),
                          label: const Text(
                            'Simulate Scan',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          onPressed: () =>
                              _triggerScan(widget.simulatedScanPayload),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Custom painter for the 4 corner framing reticle brackets.
class _ReticlePainter extends CustomPainter {
  final Color color;
  final double pulseScale;

  const _ReticlePainter({
    required this.color,
    required this.pulseScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = 3.5 * pulseScale;
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    const cornerLength = 32.0;
    const radius = 8.0;

    // Top-Left Corner
    final pathTL = Path()
      ..moveTo(0, cornerLength)
      ..lineTo(0, radius)
      ..arcToPoint(
        const Offset(radius, 0),
        radius: const Radius.circular(radius),
      )
      ..lineTo(cornerLength, 0);
    canvas.drawPath(pathTL, paint);

    // Top-Right Corner
    final pathTR = Path()
      ..moveTo(size.width - cornerLength, 0)
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(
        Offset(size.width, radius),
        radius: const Radius.circular(radius),
      )
      ..lineTo(size.width, cornerLength);
    canvas.drawPath(pathTR, paint);

    // Bottom-Left Corner
    final pathBL = Path()
      ..moveTo(0, size.height - cornerLength)
      ..lineTo(0, size.height - radius)
      ..arcToPoint(
        Offset(radius, size.height),
        radius: const Radius.circular(radius),
      )
      ..lineTo(cornerLength, size.height);
    canvas.drawPath(pathBL, paint);

    // Bottom-Right Corner
    final pathBR = Path()
      ..moveTo(size.width - cornerLength, size.height)
      ..lineTo(size.width - radius, size.height)
      ..arcToPoint(
        Offset(size.width, size.height - radius),
        radius: const Radius.circular(radius),
      )
      ..lineTo(size.width, size.height - cornerLength);
    canvas.drawPath(pathBR, paint);
  }

  @override
  bool shouldRepaint(covariant _ReticlePainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.pulseScale != pulseScale;
  }
}
