import 'dart:io';
import 'dart:typed_data';

import 'package:camscanner_app/main.dart';
import 'package:camscanner_app/models/scanned_document.dart';
import 'package:camscanner_app/screens/document_detail_screen.dart';
import 'package:camscanner_app/services/document_storage_service.dart';
import 'package:camscanner_app/services/export_service.dart';
import 'package:camscanner_app/services/image_processing_service.dart';
import 'package:camscanner_app/services/permission_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _FakePermissionService extends PermissionService {
  const _FakePermissionService({required this.cameraResult});

  final PermissionResult cameraResult;

  @override
  Future<PermissionResult> requestCameraPermission() async => cameraResult;
}

Uint8List _createSampleJpgBytes({int width = 100, int height = 140}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(245, 245, 245));
  return Uint8List.fromList(img.encodeJpg(image, quality: 85));
}

void main() {
  late Directory tempDir;
  late DocumentStorageService storageService;
  late ExportService exportService;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('camscanner_test_');
    storageService = DocumentStorageService(
      baseDirectoryProvider: () async => tempDir,
    );
    exportService = ExportService(
      tempDirectoryProvider: () async => tempDir,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('DocumentStorageService', () {
    test('membuat, memuat, menambah halaman, mengganti judul, mengurutkan, dan menghapus', () async {
      final initial = await storageService.loadDocuments();
      expect(initial, isEmpty);

      final img1 = _createSampleJpgBytes();
      final img2 = _createSampleJpgBytes();

      var doc = await storageService.createDocument(
        pageBytes: img1,
        filter: ScanFilter.magicColor,
        title: 'KTP & KK',
      );
      expect(doc.title, 'KTP & KK');
      expect(doc.pages.length, 1);
      expect(File(doc.pages.first.imagePath).existsSync(), isTrue);

      doc = await storageService.addPageToDocument(
        documentId: doc.id,
        pageBytes: img2,
        filter: ScanFilter.blackAndWhite,
      );
      expect(doc.pages.length, 2);

      final firstPageId = doc.pages.first.id;
      final secondPageId = doc.pages.last.id;

      doc = await storageService.reorderPages(doc.id, 0, 1);
      expect(doc.pages.first.id, secondPageId);
      expect(doc.pages.last.id, firstPageId);

      doc = await storageService.renameDocument(doc.id, 'Dokumen Baru');
      expect(doc.title, 'Dokumen Baru');

      doc = await storageService.deletePage(doc.id, secondPageId);
      expect(doc.pages.length, 1);

      await storageService.deleteDocument(doc.id);
      final afterDelete = await storageService.loadDocuments();
      expect(afterDelete, isEmpty);
    });
  });

  group('ImageProcessingService.orderCorners', () {
    test('mengurutkan 4 sudut menjadi [TL, TR, BR, BL]', () {
      final unordered = const [
        Offset(0.85, 0.90),
        Offset(0.10, 0.85),
        Offset(0.88, 0.12),
        Offset(0.12, 0.10),
      ];
      final ordered = ImageProcessingService.orderCorners(unordered);
      expect(ordered[0], const Offset(0.12, 0.10));
      expect(ordered[1], const Offset(0.88, 0.12));
      expect(ordered[2], const Offset(0.85, 0.90));
      expect(ordered[3], const Offset(0.10, 0.85));
    });

    test('mengembalikan sudut default jika jumlah titik bukan 4', () {
      final fallback = ImageProcessingService.orderCorners(const [Offset.zero]);
      expect(fallback.length, 4);
      expect(fallback, DetectedDocumentBounds.defaultCorners());
    });
  });

  group('ExportService.generatePdf', () {
    test('menghasilkan file PDF valid dari dokumen multi-halaman', () async {
      var doc = await storageService.createDocument(
        pageBytes: _createSampleJpgBytes(width: 120, height: 180),
        filter: ScanFilter.original,
        title: 'Laporan Uji',
      );
      doc = await storageService.addPageToDocument(
        documentId: doc.id,
        pageBytes: _createSampleJpgBytes(width: 180, height: 120),
        filter: ScanFilter.grayscale,
      );

      final pdfFile = await exportService.generatePdf(doc);
      expect(pdfFile.existsSync(), isTrue);
      final pdfBytes = await pdfFile.readAsBytes();
      expect(pdfBytes.length, greaterThan(100));
      // Header PDF standar diawali "%PDF-"
      expect(String.fromCharCodes(pdfBytes.take(5)), '%PDF-');
    });
  });

  group('Widget Tests', () {
    testWidgets('HomeScreen menampilkan empty state saat belum ada dokumen',
        (tester) async {
      await tester.pumpWidget(
        CamScannerApp(
          storageService: storageService,
          permissionService: const _FakePermissionService(
            cameraResult: PermissionResult(
              isGranted: false,
              isPermanentlyDenied: false,
            ),
          ),
          exportService: exportService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('CamScanner'), findsOneWidget);
      expect(find.text('Belum Ada Dokumen'), findsOneWidget);
      expect(find.text('Scan'), findsOneWidget);
    });

    testWidgets(
        'HomeScreen menampilkan sheet sumber dan dialog pengaturan saat izin kamera ditolak permanen',
        (tester) async {
      await tester.pumpWidget(
        CamScannerApp(
          storageService: storageService,
          permissionService: const _FakePermissionService(
            cameraResult: PermissionResult(
              isGranted: false,
              isPermanentlyDenied: true,
              message: 'Izin kamera ditolak permanen.',
            ),
          ),
          exportService: exportService,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Scan'));
      await tester.pumpAndSettle();

      expect(find.text('Kamera'), findsOneWidget);
      expect(find.text('Galeri Foto'), findsOneWidget);
      expect(find.text('File Manager'), findsOneWidget);

      await tester.tap(find.text('Kamera'));
      await tester.pumpAndSettle();

      expect(find.text('Izin Kamera Diperlukan'), findsOneWidget);
      expect(find.text('Buka Pengaturan'), findsOneWidget);
    });

    testWidgets('HomeScreen dan DocumentDetailScreen menampilkan dokumen tersimpan',
        (tester) async {
      final doc = await storageService.createDocument(
        pageBytes: _createSampleJpgBytes(),
        filter: ScanFilter.magicColor,
        title: 'Kontrak Kerja',
      );

      await tester.pumpWidget(
        CamScannerApp(
          storageService: storageService,
          permissionService: const _FakePermissionService(
            cameraResult: PermissionResult(
              isGranted: true,
              isPermanentlyDenied: false,
            ),
          ),
          exportService: exportService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Kontrak Kerja'), findsOneWidget);
      expect(find.textContaining('1 halaman'), findsOneWidget);

      await tester.tap(find.text('Kontrak Kerja'));
      await tester.pumpAndSettle();

      expect(find.byType(DocumentDetailScreen), findsOneWidget);
      expect(find.text('Halaman 1'), findsOneWidget);
      expect(find.text('Filter: Magic Color'), findsOneWidget);
      expect(doc.pages.length, 1);
    });
  });
}
