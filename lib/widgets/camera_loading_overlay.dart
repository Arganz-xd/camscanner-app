import 'package:material_ui/material_ui.dart';

/// Shows one loading state at a time for camera initialization and image import.
class CameraLoadingOverlay extends StatelessWidget {
  const CameraLoadingOverlay({
    super.key,
    required this.isImporting,
    required this.isInitializing,
  });

  final bool isImporting;
  final bool isInitializing;

  @override
  Widget build(BuildContext context) {
    if (isImporting) {
      return Positioned.fill(
        child: ColoredBox(
          color: Colors.black54,
          child: const Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: Colors.white),
                SizedBox(height: 12),
                Text(
                  'Memuat gambar...',
                  style: TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (isInitializing) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return const SizedBox.shrink();
  }
}
