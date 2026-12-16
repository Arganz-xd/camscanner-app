import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/scanned_document.dart';
import '../services/document_storage_service.dart';
import '../services/export_service.dart';
import '../services/permission_service.dart';
import 'camera_screen.dart';
import 'crop_screen.dart';
import 'document_detail_screen.dart';
import 'filter_preview_screen.dart';

/// Halaman utama yang menampilkan daftar dokumen tersimpan dan tombol scan baru.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.storageService,
    required this.permissionService,
    required this.exportService,
  });

  final DocumentStorageService storageService;
  final PermissionService permissionService;
  final ExportService exportService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<ScannedDocument> _documents = const [];
  bool _isLoading = true;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _loadDocuments();
  }

  Future<void> _loadDocuments() async {
    setState(() => _isLoading = true);
    final docs = await widget.storageService.loadDocuments();
    if (!mounted) return;
    setState(() {
      _documents = docs;
      _isLoading = false;
    });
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

  Future<void> _startNewScan() async {
    final perm = await widget.permissionService.requestCameraPermission();
    if (!perm.isGranted) {
      if (!mounted) return;
      if (perm.isPermanentlyDenied) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Izin Kamera Diperlukan'),
            content: Text(
              perm.message ??
                  'Izin kamera ditolak permanen. Buka Pengaturan untuk mengaktifkannya.',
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

    setState(() => _isSaving = true);
    try {
      final newDoc = await widget.storageService.createDocument(
        pageBytes: filtered.bytes,
        filter: filtered.filter,
      );
      await _loadDocuments();
      if (!mounted) return;
      setState(() => _isSaving = false);
      await _openDocument(newDoc);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showSnack('Gagal menyimpan dokumen: $e', isError: true);
    }
  }

  Future<void> _openDocument(ScannedDocument doc) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DocumentDetailScreen(
          initialDocument: doc,
          storageService: widget.storageService,
          exportService: widget.exportService,
          permissionService: widget.permissionService,
        ),
      ),
    );
    await _loadDocuments();
  }

  Future<void> _deleteDocument(ScannedDocument doc) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus Dokumen?'),
        content: Text(
          'Hapus "${doc.title}" beserta seluruh halamannya?',
        ),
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
      await widget.storageService.deleteDocument(doc.id);
      await _loadDocuments();
      _showSnack('Dokumen "${doc.title}" dihapus.');
    } catch (e) {
      _showSnack('Gagal menghapus dokumen: $e', isError: true);
    }
  }

  Future<void> _exportPdf(ScannedDocument doc) async {
    if (doc.pages.isEmpty) {
      _showSnack('Dokumen kosong, tidak bisa diekspor.', isError: true);
      return;
    }
    setState(() => _isSaving = true);
    try {
      final pdfFile = await widget.exportService.generatePdf(doc);
      if (!mounted) return;
      setState(() => _isSaving = false);
      await widget.exportService.shareFiles(
        [pdfFile.path],
        subject: doc.title,
        text: 'Dokumen PDF: ${doc.title}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      _showSnack('Gagal mengekspor PDF: $e', isError: true);
    }
  }

  String _formatDate(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('CamScanner'),
        centerTitle: false,
      ),
      body: Stack(
        children: [
          if (_isLoading)
            const Center(child: CircularProgressIndicator())
          else if (_documents.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.document_scanner_outlined,
                      size: 80,
                      color: colorScheme.primary.withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Belum Ada Dokumen',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tekan tombol Scan di bawah untuk memindai dokumen pertama Anda.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                    ),
                  ],
                ),
              ),
            )
          else
            RefreshIndicator(
              onRefresh: _loadDocuments,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                itemCount: _documents.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final doc = _documents[index];
                  final coverPath =
                      doc.pages.isNotEmpty ? doc.pages.first.imagePath : null;

                  return Card(
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 52,
                          height: 68,
                          child: coverPath != null
                              ? Image.file(
                                  File(coverPath),
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const _ThumbnailPlaceholder(),
                                )
                              : const _ThumbnailPlaceholder(),
                        ),
                      ),
                      title: Text(
                        doc.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${doc.pages.length} halaman • ${_formatDate(doc.updatedAt)}',
                      ),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          switch (value) {
                            case 'pdf':
                              _exportPdf(doc);
                            case 'delete':
                              _deleteDocument(doc);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(
                            value: 'pdf',
                            child: Text('Bagikan PDF'),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text('Hapus Dokumen'),
                          ),
                        ],
                      ),
                      onTap: () => _openDocument(doc),
                    ),
                  );
                },
              ),
            ),
          if (_isSaving)
            Container(
              color: Colors.black45,
              child: const Center(
                child: CircularProgressIndicator(),
              ),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isSaving ? null : _startNewScan,
        icon: const Icon(Icons.document_scanner),
        label: const Text('Scan'),
      ),
    );
  }
}

class _ThumbnailPlaceholder extends StatelessWidget {
  const _ThumbnailPlaceholder();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.description_outlined),
    );
  }
}
