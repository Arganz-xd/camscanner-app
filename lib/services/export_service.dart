import 'dart:io';

import 'package:gal/gal.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../models/scanned_document.dart';
import 'permission_service.dart';

/// Service untuk ekspor dokumen menjadi PDF, simpan ke galeri, dan share.
class ExportService {
  ExportService({
    PermissionService? permissionService,
    Future<Directory> Function()? tempDirectoryProvider,
  })  : _permissionService = permissionService ?? const PermissionService(),
        _tempDirectoryProvider =
            tempDirectoryProvider ?? getTemporaryDirectory;

  final PermissionService _permissionService;
  final Future<Directory> Function() _tempDirectoryProvider;

  /// Menggabungkan seluruh halaman [document] menjadi file PDF di direktori sementara.
  Future<File> generatePdf(ScannedDocument document) async {
    if (document.pages.isEmpty) {
      throw StateError('Dokumen tidak memiliki halaman untuk diekspor.');
    }

    final pdf = pw.Document();

    for (final page in document.pages) {
      final file = File(page.imagePath);
      if (!await file.exists()) continue;

      final rawBytes = await file.readAsBytes();
      final decoded = img.decodeImage(rawBytes);
      final isLandscape =
          decoded != null && decoded.width > decoded.height;
      final pageFormat =
          isLandscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;

      final memoryImage = pw.MemoryImage(rawBytes);
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: const pw.EdgeInsets.all(16),
          build: (context) => pw.Center(
            child: pw.Image(memoryImage, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }

    if (pdf.document.pdfPageList.pages.isEmpty) {
      throw StateError('Tidak ada file halaman yang valid untuk dibuat PDF.');
    }

    final tempDir = await _tempDirectoryProvider();
    final safeName = _sanitizeFileName(document.title);
    final outFile = File(
      '${tempDir.path}${Platform.pathSeparator}${safeName}_${DateTime.now().millisecondsSinceEpoch}.pdf',
    );
    await outFile.writeAsBytes(await pdf.save(), flush: true);
    return outFile;
  }

  /// Menyimpan gambar halaman ke galeri perangkat menggunakan `gal`.
  Future<void> saveImageToGallery(String imagePath) async {
    final permission = await _permissionService.requestGalleryPermission();
    if (!permission.isGranted) {
      throw StateError(
        permission.message ?? 'Izin akses galeri tidak diberikan.',
      );
    }
    await Gal.putImage(imagePath, album: 'CamScanner');
  }

  /// Membagikan satu atau lebih file (PDF atau gambar) melalui OS share sheet.
  Future<ShareResult> shareFiles(
    List<String> filePaths, {
    String? subject,
    String? text,
  }) async {
    final xFiles = filePaths.map((p) => XFile(p)).toList();
    return SharePlus.instance.share(
      ShareParams(
        files: xFiles,
        subject: subject,
        text: text,
      ),
    );
  }

  String _sanitizeFileName(String name) {
    final cleaned = name.trim().replaceAll(RegExp(r'[^\w\s-]+'), '_');
    return cleaned.isEmpty ? 'document' : cleaned.replaceAll(RegExp(r'\s+'), '_');
  }
}
