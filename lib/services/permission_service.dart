import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:permission_handler/permission_handler.dart';

/// Hasil pengecekan/permintaan izin runtime.
class PermissionResult {
  const PermissionResult({
    required this.isGranted,
    required this.isPermanentlyDenied,
    this.message,
  });

  final bool isGranted;
  final bool isPermanentlyDenied;
  final String? message;
}

/// Service untuk mengelola izin kamera dan akses galeri/penyimpanan.
class PermissionService {
  const PermissionService();

  /// Memeriksa dan meminta izin kamera.
  Future<PermissionResult> requestCameraPermission() async {
    if (kIsWeb) {
      return const PermissionResult(isGranted: true, isPermanentlyDenied: false);
    }

    var status = await Permission.camera.status;
    if (status.isGranted) {
      return const PermissionResult(isGranted: true, isPermanentlyDenied: false);
    }

    if (status.isPermanentlyDenied || status.isRestricted) {
      return const PermissionResult(
        isGranted: false,
        isPermanentlyDenied: true,
        message:
            'Izin kamera ditolak permanen. Buka Pengaturan aplikasi untuk mengaktifkan akses kamera.',
      );
    }

    status = await Permission.camera.request();
    if (status.isGranted) {
      return const PermissionResult(isGranted: true, isPermanentlyDenied: false);
    }

    return PermissionResult(
      isGranted: false,
      isPermanentlyDenied: status.isPermanentlyDenied || status.isRestricted,
      message: status.isPermanentlyDenied
          ? 'Izin kamera ditolak permanen. Buka Pengaturan aplikasi untuk mengaktifkan akses kamera.'
          : 'Izin kamera diperlukan untuk memindai dokumen.',
    );
  }

  /// Memeriksa dan meminta izin penyimpanan / galeri untuk menyimpan hasil scan.
  Future<PermissionResult> requestGalleryPermission() async {
    if (kIsWeb) {
      return const PermissionResult(
        isGranted: false,
        isPermanentlyDenied: false,
        message: 'Simpan ke galeri hanya didukung pada perangkat mobile/desktop.',
      );
    }

    final hasAccess = await Gal.hasPermission(toAlbum: true);
    if (hasAccess) {
      return const PermissionResult(isGranted: true, isPermanentlyDenied: false);
    }

    final granted = await Gal.requestPermission(toAlbum: true);
    if (granted) {
      return const PermissionResult(isGranted: true, isPermanentlyDenied: false);
    }

    final photosStatus = await Permission.photos.status;
    final storageStatus = await Permission.storage.status;
    final permanentlyDenied = photosStatus.isPermanentlyDenied ||
        storageStatus.isPermanentlyDenied;

    return PermissionResult(
      isGranted: false,
      isPermanentlyDenied: permanentlyDenied,
      message: permanentlyDenied
          ? 'Izin akses galeri ditolak permanen. Aktifkan izin di Pengaturan aplikasi.'
          : 'Izin akses galeri diperlukan untuk menyimpan gambar hasil pindaian.',
    );
  }

  /// Membuka halaman pengaturan aplikasi di sistem operasi.
  Future<bool> openSettings() => openAppSettings();
}
