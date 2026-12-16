import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../services/image_processing_service.dart';
import '../widgets/corner_crop_painter.dart';

/// Layar untuk mendeteksi otomatis dan menyesuaikan 4 sudut dokumen secara manual.
class CropScreen extends StatefulWidget {
  const CropScreen({
    super.key,
    required this.imagePath,
    this.imageProcessingService = const ImageProcessingService(),
  });

  final String imagePath;
  final ImageProcessingService imageProcessingService;

  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends State<CropScreen> {
  List<Offset> _normalizedCorners = DetectedDocumentBounds.defaultCorners();
  int _imageWidth = 1000;
  int _imageHeight = 1400;
  int _rotationTurns = 0;
  int? _activeCornerIndex;
  bool _isDetecting = true;
  bool _isCropping = false;
  bool _autoDetected = false;
  String? _displayPath;

  @override
  void initState() {
    super.initState();
    _prepareAndDetect();
  }

  Future<void> _prepareAndDetect() async {
    setState(() => _isDetecting = true);
    try {
      // Pastikan orientasi EXIF sudah dibake agar ukuran & tampilan konsisten.
      final bakedBytes =
          await widget.imageProcessingService.bakeExifOrientation(widget.imagePath);
      final normalizedFile = File('${widget.imagePath}_baked.jpg');
      await normalizedFile.writeAsBytes(bakedBytes, flush: true);

      final bounds = await widget.imageProcessingService
          .detectDocumentCorners(normalizedFile.path);
      if (!mounted) return;
      setState(() {
        _displayPath = normalizedFile.path;
        _normalizedCorners = bounds.corners;
        _imageWidth = bounds.imageWidth;
        _imageHeight = bounds.imageHeight;
        _autoDetected = bounds.detectedAutomatically;
        _isDetecting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _displayPath = widget.imagePath;
        _normalizedCorners = DetectedDocumentBounds.defaultCorners();
        _isDetecting = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Deteksi otomatis gagal, gunakan sudut manual: $e')),
      );
    }
  }

  void _resetCorners() {
    setState(() {
      _normalizedCorners = DetectedDocumentBounds.defaultCorners();
    });
  }

  void _rotateClockwise() {
    setState(() {
      _rotationTurns = (_rotationTurns + 1) % 4;
    });
  }

  Future<void> _applyCrop() async {
    if (_isCropping || _isDetecting) return;
    setState(() => _isCropping = true);

    try {
      final sourcePath = _displayPath ?? widget.imagePath;
      final croppedBytes =
          await widget.imageProcessingService.cropPerspectiveAndRotate(
        imagePath: sourcePath,
        normalizedCorners: _normalizedCorners,
        rotationQuarterTurns: _rotationTurns,
      );
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List>(croppedBytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isCropping = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memotong dokumen: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final imagePath = _displayPath ?? widget.imagePath;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Sesuaikan Tepi Dokumen'),
        actions: [
          IconButton(
            tooltip: 'Putar 90°',
            onPressed: (_isDetecting || _isCropping) ? null : _rotateClockwise,
            icon: const Icon(Icons.rotate_right),
          ),
          IconButton(
            tooltip: 'Reset Sudut',
            onPressed: (_isDetecting || _isCropping) ? null : _resetCorners,
            icon: const Icon(Icons.crop_free),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!_isDetecting)
            Container(
              width: double.infinity,
              color: Colors.grey.shade900,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              child: Text(
                _autoDetected
                    ? 'Tepi dokumen terdeteksi otomatis. Geser titik sudut jika perlu.'
                    : 'Geser 4 titik sudut ke ujung dokumen.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isOddTurn = _rotationTurns.isOdd;
                  final availW =
                      isOddTurn ? constraints.maxHeight : constraints.maxWidth;
                  final availH =
                      isOddTurn ? constraints.maxWidth : constraints.maxHeight;

                  final imgAspect = _imageWidth / _imageHeight;
                  final boxAspect = availW / availH;

                  double renderW;
                  double renderH;
                  if (imgAspect > boxAspect) {
                    renderW = availW;
                    renderH = renderW / imgAspect;
                  } else {
                    renderH = availH;
                    renderW = renderH * imgAspect;
                  }

                  final pixelCorners = _normalizedCorners
                      .map((c) => Offset(c.dx * renderW, c.dy * renderH))
                      .toList();

                  return Center(
                    child: RotatedBox(
                      quarterTurns: _rotationTurns,
                      child: SizedBox(
                        width: renderW,
                        height: renderH,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.file(
                              File(imagePath),
                              fit: BoxFit.fill,
                              errorBuilder: (_, _, _) => const Center(
                                child: Text(
                                  'Gagal memuat gambar',
                                  style: TextStyle(color: Colors.white),
                                ),
                              ),
                            ),
                            if (!_isDetecting)
                              GestureDetector(
                                onPanStart: (details) => _onPanStart(
                                  details.localPosition,
                                  pixelCorners,
                                ),
                                onPanUpdate: (details) => _onPanUpdate(
                                  details.localPosition,
                                  renderW,
                                  renderH,
                                ),
                                onPanEnd: (_) =>
                                    setState(() => _activeCornerIndex = null),
                                child: CustomPaint(
                                  painter: CornerCropPainter(
                                    corners: pixelCorners,
                                    activeIndex: _activeCornerIndex,
                                    primaryColor: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            if (_isDetecting || _isCropping)
                              Container(
                                color: Colors.black54,
                                child: Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircularProgressIndicator(
                                        color: Colors.white,
                                      ),
                                      const SizedBox(height: 12),
                                      Text(
                                        _isDetecting
                                            ? 'Mendeteksi tepi dokumen...'
                                            : 'Meluruskan dokumen...',
                                        style: const TextStyle(color: Colors.white),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed:
                          _isCropping ? null : () => Navigator.of(context).pop(),
                      child: const Text('Foto Ulang'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      onPressed:
                          (_isDetecting || _isCropping) ? null : _applyCrop,
                      icon: const Icon(Icons.check),
                      label: const Text('Lanjut'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _onPanStart(Offset localPos, List<Offset> pixelCorners) {
    const hitRadius = 42.0;
    int? nearest;
    double bestDist = double.infinity;

    for (var i = 0; i < pixelCorners.length; i++) {
      final dist = (pixelCorners[i] - localPos).distance;
      if (dist < hitRadius && dist < bestDist) {
        bestDist = dist;
        nearest = i;
      }
    }
    setState(() => _activeCornerIndex = nearest);
  }

  void _onPanUpdate(Offset localPos, double width, double height) {
    final idx = _activeCornerIndex;
    if (idx == null) return;

    final nx = (localPos.dx / width).clamp(0.0, 1.0);
    final ny = (localPos.dy / height).clamp(0.0, 1.0);

    final updated = [..._normalizedCorners];
    updated[idx] = Offset(nx, ny);
    setState(() => _normalizedCorners = updated);
  }
}
