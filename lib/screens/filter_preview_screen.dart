import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../models/scanned_document.dart';
import '../services/image_processing_service.dart';

/// Hasil pemilihan filter yang dikembalikan oleh [FilterPreviewScreen].
class FilteredPageResult {
  const FilteredPageResult({
    required this.bytes,
    required this.filter,
  });

  final Uint8List bytes;
  final ScanFilter filter;
}

/// Layar preview hasil crop dengan pilihan preset filter peningkatan dokumen.
class FilterPreviewScreen extends StatefulWidget {
  const FilterPreviewScreen({
    super.key,
    required this.croppedBytes,
    this.imageProcessingService = const ImageProcessingService(),
  });

  final Uint8List croppedBytes;
  final ImageProcessingService imageProcessingService;

  @override
  State<FilterPreviewScreen> createState() => _FilterPreviewScreenState();
}

class _FilterPreviewScreenState extends State<FilterPreviewScreen> {
  final Map<ScanFilter, Uint8List> _filterCache = {};
  ScanFilter _selectedFilter = ScanFilter.magicColor;
  bool _isProcessing = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _filterCache[ScanFilter.original] = widget.croppedBytes;
    _selectFilter(ScanFilter.magicColor);
  }

  Future<void> _selectFilter(ScanFilter filter) async {
    setState(() {
      _selectedFilter = filter;
      _errorMessage = null;
    });

    if (_filterCache.containsKey(filter)) {
      setState(() => _isProcessing = false);
      return;
    }

    setState(() => _isProcessing = true);
    try {
      final result = await widget.imageProcessingService.applyFilter(
        sourceBytes: widget.croppedBytes,
        filter: filter,
      );
      if (!mounted) return;
      setState(() {
        _filterCache[filter] = result;
        if (_selectedFilter == filter) {
          _isProcessing = false;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isProcessing = false;
        _errorMessage = 'Gagal menerapkan filter ${filter.label}: $e';
      });
    }
  }

  Future<void> _rotateResult() async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);
    try {
      final rotatedOriginal = await widget.imageProcessingService
          .rotateImageBytes(_filterCache[ScanFilter.original]!, 90);
      _filterCache
        ..clear()
        ..[ScanFilter.original] = rotatedOriginal;
      await _selectFilter(_selectedFilter);
    } catch (e) {
      if (!mounted) return;
      setState(() => _isProcessing = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal memutar gambar: $e')),
      );
    }
  }

  void _confirmSave() {
    final bytes = _filterCache[_selectedFilter];
    if (bytes == null || _isProcessing) return;
    Navigator.of(context).pop(
      FilteredPageResult(bytes: bytes, filter: _selectedFilter),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previewBytes =
        _filterCache[_selectedFilter] ?? widget.croppedBytes;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Filter Dokumen'),
        actions: [
          IconButton(
            tooltip: 'Putar 90°',
            onPressed: _isProcessing ? null : _rotateResult,
            icon: const Icon(Icons.rotate_right),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: InteractiveViewer(
                    minScale: 0.8,
                    maxScale: 4.0,
                    child: Center(
                      child: Image.memory(
                        previewBytes,
                        fit: BoxFit.contain,
                        gaplessPlayback: true,
                      ),
                    ),
                  ),
                ),
                if (_isProcessing)
                  Container(
                    color: Colors.black45,
                    child: const Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(color: Colors.white),
                          SizedBox(height: 12),
                          Text(
                            'Memproses filter...',
                            style: TextStyle(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (_errorMessage != null)
                  Positioned(
                    bottom: 12,
                    left: 16,
                    right: 16,
                    child: Material(
                      color: Colors.red.shade800,
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Text(
                          _errorMessage!,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            color: Colors.grey.shade900,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: ScanFilter.values.map((filter) {
                  final selected = filter == _selectedFilter;
                  return Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: ChoiceChip(
                      selected: selected,
                      label: Text(filter.label),
                      onSelected: (_) => _selectFilter(filter),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              color: Colors.grey.shade900,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: _isProcessing ? null : _confirmSave,
                  icon: const Icon(Icons.save),
                  label: const Text('Simpan Halaman'),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
