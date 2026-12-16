import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../screens/camera_screen.dart';
import '../screens/crop_screen.dart';
import '../screens/filter_preview_screen.dart';
import '../widgets/scan_source_sheet.dart';
import 'image_import_service.dart';
import 'permission_service.dart';

/// Helper terpadu untuk menjalankan alur pilih sumber (kamera/galeri/file) -> crop -> filter.
class ScanFlowHelper {
  const ScanFlowHelper({
    required this.permissionService,
    required this.imageImportService,
  });

  final PermissionService permissionService;
  final ImageImportService imageImportService;

  /// Membuka pilihan sumber gambar lalu meneruskannya ke layar crop dan filter.
  /// Mengembalikan `null` jika pengguna membatalkan di salah satu tahap.
  Future<FilteredPageResult?> acquireAndProcessPage(
    BuildContext context, {
    String sheetTitle = 'Pilih Sumber Dokumen',
  }) async {
    final source = await ScanSourceSheet.show(context, title: sheetTitle);
    if (source == null || !context.mounted) return null;

    final imagePath = await _acquireImagePath(context, source);
    if (imagePath == null || !context.mounted) return null;

    final croppedBytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => CropScreen(imagePath: imagePath),
      ),
    );
    if (croppedBytes == null || !context.mounted) return null;

    return Navigator.of(context).push<FilteredPageResult>(
      MaterialPageRoute(
        builder: (_) => FilterPreviewScreen(croppedBytes: croppedBytes),
      ),
    );
  }

  Future<String?> _acquireImagePath(
    BuildContext context,
    ScanSourceOption source,
  ) async {
    switch (source) {
      case ScanSourceOption.camera:
        final perm = await permissionService.requestCameraPermission();
        if (!perm.isGranted) {
          if (!context.mounted) return null;
          if (perm.isPermanentlyDenied) {
            await _showOpenSettingsDialog(
              context,
              title: 'Izin Kamera Diperlukan',
              message: perm.message ??
                  'Izin kamera ditolak permanen. Buka Pengaturan untuk mengaktifkannya.',
            );
          } else {
            _showErrorSnack(context, perm.message ?? 'Izin kamera ditolak.');
          }
          return null;
        }
        if (!context.mounted) return null;
        return Navigator.of(context).push<String>(
          MaterialPageRoute(
            builder: (_) => CameraScreen(
              imageImportService: imageImportService,
              permissionService: permissionService,
            ),
          ),
        );

      case ScanSourceOption.gallery:
      case ScanSourceOption.fileManager:
        final importSource = source == ScanSourceOption.gallery
            ? ImageImportSource.gallery
            : ImageImportSource.fileManager;
        final result = await imageImportService.pickImage(importSource);
        if (!context.mounted || result.isCancelled) return null;

        if (result.isSuccess) {
          return result.imagePath;
        }

        if (result.permissionPermanentlyDenied) {
          await _showOpenSettingsDialog(
            context,
            title: 'Izin Akses Diperlukan',
            message: result.errorMessage ??
                'Izin akses galeri/file diperlukan untuk memilih gambar.',
          );
        } else {
          _showErrorSnack(
            context,
            result.errorMessage ?? 'Gagal mengimpor gambar.',
          );
        }
        return null;
    }
  }

  Future<void> _showOpenSettingsDialog(
    BuildContext context, {
    required String title,
    required String message,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Tutup'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              permissionService.openSettings();
            },
            child: const Text('Buka Pengaturan'),
          ),
        ],
      ),
    );
  }

  void _showErrorSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }
}
