import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// Full-screen avatar crop & pan/zoom adjuster.
///
/// Users can drag to reposition and pinch or use the zoom slider to scale
/// their profile photo inside a circular avatar guide before uploading.
class UcAvatarCropScreen extends StatefulWidget {
  final Uint8List imageBytes;
  final String title;

  const UcAvatarCropScreen({
    super.key,
    required this.imageBytes,
    this.title = 'Adjust Photo',
  });

  /// Opens [UcAvatarCropScreen] as a full-screen modal route and returns the
  /// cropped 512x512 PNG bytes, or `null` if the user cancels.
  static Future<Uint8List?> crop(
    BuildContext context,
    Uint8List imageBytes, {
    String title = 'Adjust Photo',
  }) {
    return Navigator.of(context).push<Uint8List>(
      MaterialPageRoute<Uint8List>(
        fullscreenDialog: true,
        builder: (_) => UcAvatarCropScreen(
          imageBytes: imageBytes,
          title: title,
        ),
      ),
    );
  }

  @override
  State<UcAvatarCropScreen> createState() => _UcAvatarCropScreenState();
}

class _UcAvatarCropScreenState extends State<UcAvatarCropScreen> {
  final GlobalKey _cropKey = GlobalKey();
  final TransformationController _transformCtrl = TransformationController();

  double _scale = 1.0;
  bool _exporting = false;
  double _viewportSize = 280.0;

  @override
  void initState() {
    super.initState();
    _transformCtrl.addListener(_syncScaleFromMatrix);
  }

  @override
  void dispose() {
    _transformCtrl.removeListener(_syncScaleFromMatrix);
    _transformCtrl.dispose();
    super.dispose();
  }

  void _syncScaleFromMatrix() {
    final next = _transformCtrl.value.getMaxScaleOnAxis().clamp(1.0, 4.0);
    if ((next - _scale).abs() > 0.01 && mounted) {
      setState(() => _scale = next);
    }
  }

  void _onZoomSliderChanged(double nextScale) {
    final clamped = nextScale.clamp(1.0, 4.0);
    final current = _transformCtrl.value;
    final oldScale = current.getMaxScaleOnAxis();
    if (oldScale <= 0) return;

    final ratio = clamped / oldScale;
    final center = _viewportSize / 2;
    final updated = current.clone();
    // Zoom anchored at the center of the circular crop viewport.
    updated.translateByDouble(center, center, 0, 1);
    updated.scaleByDouble(ratio, ratio, 1, 1);
    updated.translateByDouble(-center, -center, 0, 1);
    _transformCtrl.value = updated;
    setState(() => _scale = clamped);
  }

  void _resetTransform() {
    _transformCtrl.value = Matrix4.identity();
    setState(() => _scale = 1.0);
  }

  Future<void> _confirmCrop() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary =
          _cropKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) Navigator.of(context).pop();
        return;
      }
      final pixelRatio = (512.0 / _viewportSize).clamp(1.0, 4.0);
      final ui.Image image = await boundary.toImage(pixelRatio: pixelRatio);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (!mounted) return;
      if (byteData == null) {
        Navigator.of(context).pop();
        return;
      }
      Navigator.of(context).pop(byteData.buffer.asUint8List());
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not crop photo. Please try again.')),
        );
        setState(() => _exporting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    final screenHeight = MediaQuery.sizeOf(context).height;
    _viewportSize = math.min(
      math.max(200.0, screenWidth - 48.0),
      math.min(320.0, math.max(200.0, screenHeight - 300.0)),
    );

    const canvasBg = Color(0xFF0B0B10);
    const brandColor = Color(0xFF605BFF);

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: canvasBg,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Cancel',
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          icon: const Icon(Icons.close_rounded),
          onPressed: _exporting ? null : () => Navigator.of(context).pop(),
        ),
        title: Text(
          widget.title,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _exporting ? null : _resetTransform,
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: Colors.white70,
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text(
                'Pinch to zoom and drag to position your photo inside the circle.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: Colors.white70),
              ),
            ),
            Expanded(
              child: Center(
                child: SizedBox(
                  width: _viewportSize,
                  height: _viewportSize,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Captured square image layer (clean, without guide overlay)
                      ClipRect(
                        child: RepaintBoundary(
                          key: _cropKey,
                          child: Container(
                            color: canvasBg,
                            width: _viewportSize,
                            height: _viewportSize,
                            child: InteractiveViewer(
                              transformationController: _transformCtrl,
                              minScale: 1.0,
                              maxScale: 4.0,
                              boundaryMargin: const EdgeInsets.all(200),
                              clipBehavior: Clip.none,
                              child: SizedBox(
                                width: _viewportSize,
                                height: _viewportSize,
                                child: Image.memory(
                                  widget.imageBytes,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      // Circular cutout overlay guide (excluded from RepaintBoundary)
                      IgnorePointer(
                        child: CustomPaint(
                          painter: _CircularMaskPainter(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.zoom_out_rounded,
                        size: 20,
                        color: Colors.white70,
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            activeTrackColor: brandColor,
                            inactiveTrackColor: Colors.white24,
                            thumbColor: Colors.white,
                            overlayColor: brandColor.withValues(alpha: 0.2),
                          ),
                          child: Slider(
                            value: _scale,
                            min: 1.0,
                            max: 4.0,
                            onChanged: _exporting ? null : _onZoomSliderChanged,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.zoom_in_rounded,
                        size: 20,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _exporting
                              ? null
                              : () => Navigator.of(context).pop(),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white24),
                            shape: RoundedRectangleBorder(
                              borderRadius: AppRadius.roundedMd,
                            ),
                          ),
                          child: const Text(
                            'Cancel',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: _exporting ? null : _confirmCrop,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 48),
                            backgroundColor: brandColor,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: AppRadius.roundedMd,
                            ),
                          ),
                          child: _exporting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text(
                                  'Use Photo',
                                  style: TextStyle(fontWeight: FontWeight.w600),
                                ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircularMaskPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2;

    final maskPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect)
      ..addOval(Rect.fromCircle(center: center, radius: radius));

    canvas.drawPath(
      maskPath,
      Paint()..color = const Color(0xAA0B0B10),
    );

    canvas.drawCircle(
      center,
      radius - 0.75,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
