import 'dart:io';
import 'dart:isolate';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

/// Sumber impor gambar untuk pemindaian dokumen.
enum ImageImportSource {
  gallery,
  fileManager,
}

/// Hasil pemilihan gambar dari galeri atau file manager.
class ImageImportResult {
  const ImageImportResult._({
    this.imagePath,
    this.isCancelled = false,
    this.errorMessage,
    this.permissionPermanentlyDenied = false,
  });

  factory ImageImportResult.success(String path) =>
      ImageImportResult._(imagePath: path);

  factory ImageImportResult.cancelled() =>
      const ImageImportResult._(isCancelled: true);

  factory ImageImportResult.error(
    String message, {
    bool permissionPermanentlyDenied = false,
  }) =>
      ImageImportResult._(
        errorMessage: message,
        permissionPermanentlyDenied: permissionPermanentlyDenied,
      );

  final String? imagePath;
  final bool isCancelled;
  final String? errorMessage;
  final bool permissionPermanentlyDenied;

  bool get isSuccess => imagePath != null;
}

/// Service untuk memilih gambar dari Galeri maupun File Manager secara aman.
class ImageImportService {
  ImageImportService({
    ImagePicker? imagePicker,
    Future<Directory> Function()? tempDirectoryProvider,
  })  : _imagePicker = imagePicker ?? ImagePicker(),
        _tempDirectoryProvider =
            tempDirectoryProvider ?? getTemporaryDirectory;

  final ImagePicker _imagePicker;
  final Future<Directory> Function() _tempDirectoryProvider;

  /// Mengambil gambar dari [source] (galeri foto atau file manager).
  Future<ImageImportResult> pickImage(ImageImportSource source) async {
    try {
      String? selectedPath;

      switch (source) {
        case ImageImportSource.gallery:
          final picked = await _imagePicker.pickImage(
            source: ImageSource.gallery,
            requestFullMetadata: false,
          );
          if (picked == null) {
            return ImageImportResult.cancelled();
          }
          selectedPath = picked.path;
          break;

        case ImageImportSource.fileManager:
          final picked = await FilePicker.pickFile(
            type: FileType.image,
          );
          if (picked == null) {
            return ImageImportResult.cancelled();
          }
          if (picked.path != null && picked.path!.isNotEmpty) {
            selectedPath = picked.path;
          } else {
            final bytes = await picked.readAsBytes();
            if (bytes.isNotEmpty) {
              selectedPath = await _saveTempBytes(bytes, picked.name);
            }
          }
          break;
      }

      if (selectedPath == null || selectedPath.isEmpty) {
        return ImageImportResult.error(
          'Path gambar tidak tersedia dari perangkat.',
        );
      }

      final file = File(selectedPath);
      if (!await file.exists()) {
        return ImageImportResult.error(
          'File gambar yang dipilih tidak ditemukan.',
        );
      }

      final isValidImage = await _isReadableImage(selectedPath);
      if (!isValidImage) {
        return ImageImportResult.error(
          'File yang dipilih bukan format gambar yang valid atau rusak.',
        );
      }

      return ImageImportResult.success(selectedPath);
    } on PlatformException catch (e) {
      final code = e.code.toLowerCase();
      final isPermissionError =
          code.contains('denied') || code.contains('permission');
      if (isPermissionError) {
        return ImageImportResult.error(
          'Izin akses galeri/file ditolak. Aktifkan izin di Pengaturan aplikasi.',
          permissionPermanentlyDenied: true,
        );
      }
      return ImageImportResult.error(
        'Gagal memilih gambar: ${e.message ?? e.code}',
      );
    } catch (e) {
      return ImageImportResult.error('Gagal memilih gambar: $e');
    }
  }

  Future<String> _saveTempBytes(Uint8List bytes, String fileName) async {
    final dir = await _tempDirectoryProvider();
    final safeName = fileName.trim().isEmpty ? 'imported_image.jpg' : fileName;
    final outFile = File(
      '${dir.path}${Platform.pathSeparator}import_${DateTime.now().microsecondsSinceEpoch}_$safeName',
    );
    await outFile.writeAsBytes(bytes, flush: true);
    return outFile.path;
  }

  Future<bool> _isReadableImage(String path) async {
    return Isolate.run(() {
      try {
        final bytes = File(path).readAsBytesSync();
        if (bytes.isEmpty) return false;
        return img.findDecoderForData(bytes) != null;
      } catch (_) {
        return false;
      }
    });
  }
}
