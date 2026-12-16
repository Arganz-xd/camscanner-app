import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/scanned_document.dart';
import '../services/document_storage_service.dart';
import '../services/export_service.dart';
import '../services/permission_service.dart';
import 'camera_screen.dart';
import 'crop_screen.dart';
import 'filter_preview_screen.dart';

/// Layar detail dokumen multi-halaman dengan opsi tambah, urutkan, ekspor PDF, simpan ke galeri, dan share.
class DocumentDetailScreen extends StatefulWidget {
  const DocumentDetailScreen({
    super.key,
    required this.initialDocument,
    required this.storageService,
    required this.exportService,
    required this.permissionService,
  });

  final ScannedDocument initialDocument;
  final DocumentStorageService storageService;
  final ExportService exportService;
  final PermissionService permissionService;

  @override
  State<DocumentDetailScreen> createState() => _DocumentDetailScreenState();
}

class _DocumentDetailScreenState extends State<DocumentDetailScreen> {
  late ScannedDocument _document;
  bool _isBusy = false;
  String? _busyMessage;

  @override
  void initState() {
    super.initState();
    _document = widget.initialDocument;
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
      ),
    );
  }

  Future<void> _addPage() async {
    final perm = await widget.permissionService.requestCameraPermission();
    if (!perm.isGranted) {
      if (!mounted) return;
      if (perm.isPermanentlyDenied) {
        await _showOpenSettingsDialog(
          perm.message ?? 'Izin kamera diperlukan.',
        );
      } else {
        _showSnack(perm.message ?? 'Izin kamera ditolak.', isError: true);
      }
      return;
    }

    if (!mounted) return;
    final capturedPath = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const CameraScreen()),
    );
    if (capturedPath == null || !mounted) return;

    final croppedBytes = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CropScreen(imagePath: capturedPath),
      ),
    );
    if (croppedBytes == null || !mounted) return;

    final filtered = await Navigator.of(context).push<FilteredPageResult>(
      MaterialPageRoute(
        builder: (_) => FilterPreviewScreen(croppedBytes: croppedBytes),
      ),
    );
    if (filtered == null || !mounted) return;

    setState(() {
      _isBusy = true;
      _busyMessage = 'Menyimpan halaman baru...';
    });
    try {
      final updated = await widget.storageService.addPageToDocument(
        documentId: _document.id,
        pageBytes: filtered.bytes,
        filter: filtered.filter,
      );
      if (!mounted) return;
      setState(() {
        _document = updated;
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Halaman berhasil ditambahkan.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Gagal menyimpan halaman: $e', isError: true);
    }
  }

  Future<void> _renameDocument() async {
    final controller = TextEditingController(text: _document.title);
    final newTitle = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ganti Judul Dokumen'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Judul dokumen',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (val) => Navigator.of(context).pop(val),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (newTitle == null || newTitle.trim().isEmpty) return;

    try {
      final updated =
          await widget.storageService.renameDocument(_document.id, newTitle);
      if (!mounted) return;
      setState(() => _document = updated);
    } catch (e) {
      _showSnack('Gagal mengganti judul: $e', isError: true);
    }
  }

  Future<void> _deletePage(ScannedPage page, int index) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Halaman?'),
        content: Text('Hapus halaman ${index + 1} dari "${_document.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final updated =
          await widget.storageService.deletePage(_document.id, page.id);
      if (!mounted) return;
      setState(() => _document = updated);
      _showSnack('Halaman dihapus.');
    } catch (e) {
      _showSnack('Gagal menghapus halaman: $e', isError: true);
    }
  }

  Future<void> _movePage(int oldIndex, int newIndex) async {
    try {
      final updated = await widget.storageService
          .reorderPages(_document.id, oldIndex, newIndex);
      if (!mounted) return;
      setState(() => _document = updated);
    } catch (e) {
      _showSnack('Gagal mengubah urutan: $e', isError: true);
    }
  }

  Future<void> _exportAndSharePdf() async {
    if (_document.pages.isEmpty) {
      _showSnack('Tambahkan minimal satu halaman terlebih dahulu.', isError: true);
      return;
    }

    setState(() {
      _isBusy = true;
      _busyMessage = 'Membuat file PDF...';
    });

    try {
      final pdfFile = await widget.exportService.generatePdf(_document);
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      await widget.exportService.shareFiles(
        [pdfFile.path],
        subject: _document.title,
        text: 'Dokumen PDF: ${_document.title}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Gagal mengekspor PDF: $e', isError: true);
    }
  }

  Future<void> _shareAllImages() async {
    final paths = _document.pages
        .map((p) => p.imagePath)
        .where((p) => File(p).existsSync())
        .toList();
    if (paths.isEmpty) {
      _showSnack('Tidak ada gambar halaman untuk dibagikan.', isError: true);
      return;
    }
    try {
      await widget.exportService.shareFiles(
        paths,
        subject: _document.title,
        text: 'Gambar dokumen: ${_document.title}',
      );
    } catch (e) {
      _showSnack('Gagal membagikan gambar: $e', isError: true);
    }
  }

  Future<void> _savePageToGallery(ScannedPage page) async {
    setState(() {
      _isBusy = true;
      _busyMessage = 'Menyimpan ke galeri...';
    });
    try {
      await widget.exportService.saveImageToGallery(page.imagePath);
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Halaman tersimpan di galeri (album CamScanner).');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Gagal menyimpan ke galeri: $e', isError: true);
    }
  }

  Future<void> _saveAllToGallery() async {
    if (_document.pages.isEmpty) {
      _showSnack('Tidak ada halaman untuk disimpan.', isError: true);
      return;
    }
    setState(() {
      _isBusy = true;
      _busyMessage = 'Menyimpan ${_document.pages.length} halaman ke galeri...';
    });
    try {
      for (final page in _document.pages) {
        if (File(page.imagePath).existsSync()) {
          await widget.exportService.saveImageToGallery(page.imagePath);
        }
      }
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Semua halaman berhasil disimpan ke galeri.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isBusy = false;
        _busyMessage = null;
      });
      _showSnack('Gagal menyimpan ke galeri: $e', isError: true);
    }
  }

  Future<void> _showOpenSettingsDialog(String message) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Izin Diperlukan'),
        content: Text(message),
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
  }

  void _openPagePreview(ScannedPage page, int index) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _FullPagePreview(
          page: page,
          pageNumber: index + 1,
          onSaveGallery: () => _savePageToGallery(page),
          onShareImage: () => widget.exportService.shareFiles(
            [page.imagePath],
            subject: '${_document.title} - Halaman ${index + 1}',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: _renameDocument,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  _document.title,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.edit, size: 18),
            ],
          ),
        ),
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              switch (value) {
                case 'rename':
                  _renameDocument();
                case 'pdf':
                  _exportAndSharePdf();
                case 'share_images':
                  _shareAllImages();
                case 'save_gallery':
                  _saveAllToGallery();
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: 'rename',
                child: ListTile(
                  leading: Icon(Icons.drive_file_rename_outline),
                  title: Text('Ganti Judul'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'pdf',
                child: ListTile(
                  leading: Icon(Icons.picture_as_pdf),
                  title: Text('Ekspor & Bagikan PDF'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'share_images',
                child: ListTile(
                  leading: Icon(Icons.share),
                  title: Text('Bagikan Gambar'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'save_gallery',
                child: ListTile(
                  leading: Icon(Icons.photo_library),
                  title: Text('Simpan Semua ke Galeri'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Stack(
        children: [
          if (_document.pages.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.note_add_outlined,
                      size: 64,
                      color: Theme.of(context).colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Belum ada halaman pada dokumen ini.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _addPage,
                      icon: const Icon(Icons.document_scanner),
                      label: const Text('Tambah Halaman'),
                    ),
                  ],
                ),
              ),
            )
          else
            ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: _document.pages.length,
              onReorderItem: _movePage,
              itemBuilder: (context, index) {
                final page = _document.pages[index];
                return Card(
                  key: ValueKey(page.id),
                  margin: const EdgeInsets.only(bottom: 12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _openPagePreview(page, index),
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 72,
                              height: 96,
                              child: Image.file(
                                File(page.imagePath),
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const ColoredBox(
                                  color: Colors.black12,
                                  child: Icon(Icons.broken_image),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Halaman ${index + 1}',
                                  style: Theme.of(context).textTheme.titleMedium,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Filter: ${page.filter.label}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 4,
                                  children: [
                                    IconButton(
                                      tooltip: 'Simpan ke Galeri',
                                      icon: const Icon(Icons.download_outlined),
                                      onPressed: () => _savePageToGallery(page),
                                    ),
                                    IconButton(
                                      tooltip: 'Bagikan Gambar',
                                      icon: const Icon(Icons.share_outlined),
                                      onPressed: () =>
                                          widget.exportService.shareFiles(
                                        [page.imagePath],
                                        subject:
                                            '${_document.title} - Halaman ${index + 1}',
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Hapus Halaman',
                                      icon: const Icon(Icons.delete_outline),
                                      onPressed: () => _deletePage(page, index),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(8.0),
                              child: Icon(Icons.drag_handle),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          if (_isBusy)
            Container(
              color: Colors.black54,
              child: Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        if (_busyMessage != null) ...[
                          const SizedBox(height: 12),
                          Text(_busyMessage!),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isBusy ? null : _exportAndSharePdf,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Bagikan PDF'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isBusy ? null : _addPage,
                  icon: const Icon(Icons.add_a_photo),
                  label: const Text('Tambah Halaman'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FullPagePreview extends StatelessWidget {
  const _FullPagePreview({
    required this.page,
    required this.pageNumber,
    required this.onSaveGallery,
    required this.onShareImage,
  });

  final ScannedPage page;
  final int pageNumber;
  final VoidCallback onSaveGallery;
  final VoidCallback onShareImage;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('Halaman $pageNumber'),
        actions: [
          IconButton(
            tooltip: 'Simpan ke Galeri',
            onPressed: onSaveGallery,
            icon: const Icon(Icons.download),
          ),
          IconButton(
            tooltip: 'Bagikan Gambar',
            onPressed: onShareImage,
            icon: const Icon(Icons.share),
          ),
        ],
      ),
      body: InteractiveViewer(
        minScale: 0.8,
        maxScale: 5.0,
        child: Center(
          child: Image.file(
            File(page.imagePath),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Text(
              'Gambar tidak ditemukan.',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
