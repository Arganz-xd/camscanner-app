import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../models/scanned_document.dart';

/// Service untuk menyimpan dan mengelola dokumen multi-halaman secara lokal.
class DocumentStorageService {
  DocumentStorageService({
    Future<Directory> Function()? baseDirectoryProvider,
  }) : _baseDirectoryProvider =
            baseDirectoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _baseDirectoryProvider;

  static const String _metadataFileName = 'documents.json';
  static const String _documentsFolderName = 'scanned_documents';

  Future<Directory> _getRootDir() async {
    final base = await _baseDirectoryProvider();
    final dir = Directory('${base.path}${Platform.pathSeparator}$_documentsFolderName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<File> _getMetadataFile() async {
    final root = await _getRootDir();
    return File('${root.path}${Platform.pathSeparator}$_metadataFileName');
  }

  /// Memuat seluruh dokumen yang tersimpan secara lokal, diurutkan terbaru lebih dulu.
  Future<List<ScannedDocument>> loadDocuments() async {
    final file = await _getMetadataFile();
    if (!await file.exists()) {
      return [];
    }
    try {
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return [];
      final decoded = jsonDecode(raw) as List<dynamic>;
      final docs = decoded
          .whereType<Map<String, dynamic>>()
          .map(ScannedDocument.fromJson)
          .toList();
      docs.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return docs;
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveDocuments(List<ScannedDocument> docs) async {
    final file = await _getMetadataFile();
    final payload = jsonEncode(docs.map((d) => d.toJson()).toList());
    await file.writeAsString(payload);
  }

  /// Membuat dokumen baru beserta halaman pertamanya dari bytes gambar.
  Future<ScannedDocument> createDocument({
    required Uint8List pageBytes,
    required ScanFilter filter,
    String? title,
  }) async {
    final now = DateTime.now();
    final docId = 'doc_${now.microsecondsSinceEpoch}';
    final pagePath = await _writePageBytes(docId, pageBytes);
    final page = ScannedPage(
      id: 'page_${now.microsecondsSinceEpoch}',
      imagePath: pagePath,
      filter: filter,
      createdAt: now,
    );

    final docs = await loadDocuments();
    final defaultTitle = title?.trim().isNotEmpty == true
        ? title!.trim()
        : _formatDefaultTitle(now);

    final newDoc = ScannedDocument(
      id: docId,
      title: defaultTitle,
      createdAt: now,
      updatedAt: now,
      pages: [page],
    );

    docs.insert(0, newDoc);
    await _saveDocuments(docs);
    return newDoc;
  }

  /// Menambahkan halaman baru ke dokumen yang sudah ada.
  Future<ScannedDocument> addPageToDocument({
    required String documentId,
    required Uint8List pageBytes,
    required ScanFilter filter,
  }) async {
    final docs = await loadDocuments();
    final index = docs.indexWhere((d) => d.id == documentId);
    if (index == -1) {
      throw StateError('Dokumen tidak ditemukan: $documentId');
    }

    final now = DateTime.now();
    final pagePath = await _writePageBytes(documentId, pageBytes);
    final newPage = ScannedPage(
      id: 'page_${now.microsecondsSinceEpoch}',
      imagePath: pagePath,
      filter: filter,
      createdAt: now,
    );

    final updatedDoc = docs[index].copyWith(
      updatedAt: now,
      pages: [...docs[index].pages, newPage],
    );
    docs[index] = updatedDoc;
    await _saveDocuments(docs);
    return updatedDoc;
  }

  /// Mengganti judul dokumen.
  Future<ScannedDocument> renameDocument(String documentId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError('Judul dokumen tidak boleh kosong');
    }
    final docs = await loadDocuments();
    final index = docs.indexWhere((d) => d.id == documentId);
    if (index == -1) {
      throw StateError('Dokumen tidak ditemukan: $documentId');
    }
    final updated = docs[index].copyWith(
      title: trimmed,
      updatedAt: DateTime.now(),
    );
    docs[index] = updated;
    await _saveDocuments(docs);
    return updated;
  }

  /// Menghapus satu halaman dari dokumen (jika halaman terakhir dihapus, daftar halaman menjadi kosong).
  Future<ScannedDocument> deletePage(String documentId, String pageId) async {
    final docs = await loadDocuments();
    final index = docs.indexWhere((d) => d.id == documentId);
    if (index == -1) {
      throw StateError('Dokumen tidak ditemukan: $documentId');
    }

    final targetDoc = docs[index];
    final pageIndex = targetDoc.pages.indexWhere((p) => p.id == pageId);
    if (pageIndex == -1) return targetDoc;

    final removed = targetDoc.pages[pageIndex];
    final updatedPages = [...targetDoc.pages]..removeAt(pageIndex);

    final file = File(removed.imagePath);
    if (await file.exists()) {
      await file.delete();
    }

    final updatedDoc = targetDoc.copyWith(
      updatedAt: DateTime.now(),
      pages: updatedPages,
    );
    docs[index] = updatedDoc;
    await _saveDocuments(docs);
    return updatedDoc;
  }

  /// Mengubah urutan halaman pada dokumen.
  Future<ScannedDocument> reorderPages(
    String documentId,
    int oldIndex,
    int newIndex,
  ) async {
    final docs = await loadDocuments();
    final docIndex = docs.indexWhere((d) => d.id == documentId);
    if (docIndex == -1) {
      throw StateError('Dokumen tidak ditemukan: $documentId');
    }
    final pages = [...docs[docIndex].pages];
    if (oldIndex < 0 || oldIndex >= pages.length) return docs[docIndex];
    if (newIndex < 0 || newIndex >= pages.length) return docs[docIndex];

    final item = pages.removeAt(oldIndex);
    pages.insert(newIndex, item);

    final updatedDoc = docs[docIndex].copyWith(
      updatedAt: DateTime.now(),
      pages: pages,
    );
    docs[docIndex] = updatedDoc;
    await _saveDocuments(docs);
    return updatedDoc;
  }

  /// Menghapus dokumen beserta seluruh file gambarnya.
  Future<void> deleteDocument(String documentId) async {
    final docs = await loadDocuments();
    docs.removeWhere((d) => d.id == documentId);
    await _saveDocuments(docs);

    final root = await _getRootDir();
    final docDir = Directory('${root.path}${Platform.pathSeparator}$documentId');
    if (await docDir.exists()) {
      await docDir.delete(recursive: true);
    }
  }

  Future<String> _writePageBytes(String docId, Uint8List bytes) async {
    final root = await _getRootDir();
    final docDir = Directory('${root.path}${Platform.pathSeparator}$docId');
    if (!await docDir.exists()) {
      await docDir.create(recursive: true);
    }
    final fileName = 'page_${DateTime.now().microsecondsSinceEpoch}.jpg';
    final file = File('${docDir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  String _formatDefaultTitle(DateTime dt) {
    final y = dt.year.toString();
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return 'Scan $y-$m-$d $hh.$mm';
  }
}
