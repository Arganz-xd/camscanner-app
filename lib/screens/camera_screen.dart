import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../services/image_import_service.dart';
import '../services/permission_service.dart';
import '../widgets/camera_loading_overlay.dart';

/// Layar kamera untuk memotret dokumen fisik atau mengimpor gambar dari galeri/file.
class CameraScreen extends StatefulWidget {
  const CameraScreen({
    super.key,
    this.imageImportService,
    this.permissionService = const PermissionService(),
  });

  final ImageImportService? imageImportService;
  final PermissionService permissionService;

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen>
    with WidgetsBindingObserver {
  CameraController? _controller;
  CameraDescription? _activeCameraDescription;
  List<CameraDescription> _cameras = const [];
  FlashMode _flashMode = FlashMode.off;
  bool _isInitializing = true;
  bool _isCapturing = false;
  bool _isImporting = false;
  String? _errorMessage;
  Future<void>? _initialization;
  int _controllerGeneration = 0;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  late final ImageImportService _importService =
      widget.imageImportService ?? ImageImportService();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initCameras();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controllerGeneration++;
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.inactive) {
      final controller = _controller;
      if (controller == null) return;

      _controllerGeneration++;
      _controller = null;
      if (mounted) {
        setState(() {
          _isInitializing = true;
          _errorMessage = null;
        });
      }
      controller.dispose();
    } else if (state == AppLifecycleState.resumed &&
        _activeCameraDescription != null &&
        _controller == null &&
        _initialization == null) {
      _initializeController(_activeCameraDescription!);
    }
  }

  Future<void> _initCameras() async {
    setState(() {
      _isInitializing = true;
      _errorMessage = null;
    });

    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        if (!mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = 'Kamera tidak tersedia pada perangkat ini.';
        });
        return;
      }

      final backCamera = _cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );
      _activeCameraDescription = backCamera;
      await _initializeController(backCamera);
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = e.description ?? 'Gagal mengakses kamera (${e.code}).';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isInitializing = false;
        _errorMessage = 'Terjadi kesalahan saat menyiapkan kamera: $e';
      });
    }
  }

  Future<void> _initializeController(CameraDescription description) async {
    if (!mounted || _initialization != null) return;

    final previous = _controller;
    final nextController = CameraController(
      description,
      ResolutionPreset.high,
      enableAudio: false,
    );
    final generation = ++_controllerGeneration;
    _controller = nextController;
    _activeCameraDescription = description;
    _isInitializing = true;
    _errorMessage = null;

    late final Future<void> initialization;
    initialization = () async {
      try {
        await previous?.dispose();
        await nextController.initialize();
        if (generation != _controllerGeneration || !mounted) {
          await nextController.dispose();
          return;
        }
        await nextController.setFlashMode(_flashMode).catchError((_) {});
        if (generation != _controllerGeneration || !mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = null;
        });
      } on CameraException catch (e) {
        if (generation != _controllerGeneration || !mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = e.description ?? 'Gagal menginisialisasi kamera.';
        });
      } catch (e) {
        if (generation != _controllerGeneration || !mounted) return;
        setState(() {
          _isInitializing = false;
          _errorMessage = 'Gagal menginisialisasi kamera: $e';
        });
      } finally {
        if (identical(_initialization, initialization)) {
          _initialization = null;
          if (mounted &&
              _lifecycleState == AppLifecycleState.resumed &&
              _controller == null &&
              _activeCameraDescription != null) {
            _initializeController(_activeCameraDescription!);
          }
        }
      }
    }();
    _initialization = initialization;
    await initialization;
  }

  Future<void> _cycleFlashMode() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    final nextMode = switch (_flashMode) {
      FlashMode.off => FlashMode.auto,
      FlashMode.auto => FlashMode.torch,
      FlashMode.torch => FlashMode.off,
      FlashMode.always => FlashMode.off,
    };

    try {
      await controller.setFlashMode(nextMode);
      if (!mounted) return;
      setState(() => _flashMode = nextMode);
    } on CameraException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Mode flash tidak didukung perangkat ini.')),
      );
    }
  }

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (controller == null ||
        !controller.value.isInitialized ||
        _isCapturing ||
        _isImporting ||
        controller.value.isTakingPicture) {
      return;
    }

    setState(() => _isCapturing = true);
    try {
      final file = await controller.takePicture();
      if (!mounted) return;
      Navigator.of(context).pop<String>(file.path);
    } on CameraException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengambil foto: ${e.description ?? e.code}'),
        ),
      );
      setState(() => _isCapturing = false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengambil foto: $e')),
      );
      setState(() => _isCapturing = false);
    }
  }

  Future<void> _importFrom(ImageImportSource source) async {
    if (_isCapturing || _isImporting) return;

    setState(() => _isImporting = true);
    final result = await _importService.pickImage(source);
    if (!mounted) return;
    setState(() => _isImporting = false);

    if (result.isCancelled) {
      return;
    }

    if (result.isSuccess) {
      Navigator.of(context).pop<String>(result.imagePath);
      return;
    }

    if (result.permissionPermanentlyDenied) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Izin Diperlukan'),
          content: Text(
            result.errorMessage ??
                'Izin akses galeri/file diperlukan untuk memilih gambar.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Tutup'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(context).pop();
                widget.permissionService.openSettings();
              },
              child: const Text('Buka Pengaturan'),
            ),
          ],
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result.errorMessage ?? 'Gagal mengimpor gambar.'),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  IconData get _flashIcon => switch (_flashMode) {
        FlashMode.off => Icons.flash_off,
        FlashMode.auto => Icons.flash_auto,
        FlashMode.torch => Icons.flashlight_on,
        FlashMode.always => Icons.flash_on,
      };

  String get _flashLabel => switch (_flashMode) {
        FlashMode.off => 'Off',
        FlashMode.auto => 'Auto',
        FlashMode.torch => 'Torch',
        FlashMode.always => 'On',
      };

  @override
  Widget build(BuildContext context) {
    final isReady =
        !_isInitializing && _errorMessage == null && _controller != null;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildCameraPreview(),
            // Tata letak Column memastikan bingkai panduan berada tepat di area tengah
            // dan tidak pernah bertabrakan dengan bar kontrol atas maupun bawah.
            Column(
              children: [
                // Bar atas: Tutup & Flash
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      _CircleActionButton(
                        icon: Icons.close,
                        tooltip: 'Tutup kamera',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      if (isReady && _controller!.value.isInitialized)
                        Container(
                          decoration: BoxDecoration(
                            color: Colors.black54,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: TextButton.icon(
                            onPressed: _cycleFlashMode,
                            icon: Icon(_flashIcon, color: Colors.white),
                            label: Text(
                              _flashLabel,
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                // Area tengah: Bingkai kotak putih simetris di ruang kosong
                Expanded(
                  child: isReady
                      ? const IgnorePointer(
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 28,
                              vertical: 16,
                            ),
                            child: _DocumentGuideFrame(),
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                // Bar bawah: Petunjuk & tombol Galeri | Shutter | File Manager
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black45,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Text(
                          'Arahkan dokumen ke dalam bingkai',
                          style: TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _LabeledCircleButton(
                            icon: Icons.photo_library_outlined,
                            label: 'Galeri',
                            onPressed: (_isCapturing || _isImporting)
                                ? null
                                : () => _importFrom(ImageImportSource.gallery),
                          ),
                          GestureDetector(
                            onTap: (!isReady || _isCapturing || _isImporting)
                                ? null
                                : _capturePhoto,
                            child: Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 4,
                                ),
                                color: _isCapturing
                                    ? Colors.white24
                                    : Colors.white12,
                              ),
                              child: Center(
                                child: _isCapturing
                                    ? const SizedBox(
                                        width: 32,
                                        height: 32,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 3,
                                        ),
                                      )
                                    : Container(
                                        width: 58,
                                        height: 58,
                                        decoration: const BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          _LabeledCircleButton(
                            icon: Icons.folder_open_outlined,
                            label: 'File',
                            onPressed: (_isCapturing || _isImporting)
                                ? null
                                : () =>
                                    _importFrom(ImageImportSource.fileManager),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            CameraLoadingOverlay(
              isImporting: _isImporting,
              isInitializing: _isInitializing,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraPreview() {
    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography, color: Colors.white54, size: 64),
              const SizedBox(height: 16),
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _initCameras,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba Lagi'),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    return Center(
      child: AspectRatio(
        aspectRatio: 1 / controller.value.aspectRatio,
        child: CameraPreview(controller),
      ),
    );
  }
}

/// Bingkai kotak putih simetris proporsional untuk memposisikan dokumen di tengah area pandang.
class _DocumentGuideFrame extends StatelessWidget {
  const _DocumentGuideFrame();

  /// Rasio lebar:tinggi standar kertas dokumen portrait (A4 ≈ 1 : 1.414).
  static const double _documentAspectRatio = 1 / 1.414;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        if (maxW <= 0 || maxH <= 0) {
          return const SizedBox.shrink();
        }

        double frameW;
        double frameH;
        if (maxW / maxH > _documentAspectRatio) {
          frameH = maxH;
          frameW = frameH * _documentAspectRatio;
        } else {
          frameW = maxW;
          frameH = frameW / _documentAspectRatio;
        }

        frameW = math.max(0, frameW);
        frameH = math.max(0, frameH);

        return Center(
          child: SizedBox(
            width: frameW,
            height: frameH,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.7),
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black54,
      shape: const CircleBorder(),
      child: IconButton(
        icon: Icon(icon, color: Colors.white),
        tooltip: tooltip,
        onPressed: onPressed,
      ),
    );
  }
}

class _LabeledCircleButton extends StatelessWidget {
  const _LabeledCircleButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.black54,
          shape: const CircleBorder(),
          child: IconButton(
            icon: Icon(icon, color: Colors.white),
            tooltip: label,
            onPressed: onPressed,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
      ],
    );
  }
}
