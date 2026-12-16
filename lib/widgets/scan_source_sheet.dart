import 'package:material_ui/material_ui.dart';

/// Pilihan sumber gambar ketika pengguna ingin memindai dokumen.
enum ScanSourceOption {
  camera,
  gallery,
  fileManager,
}

/// Bottom sheet untuk memilih sumber dokumen: Kamera, Galeri Foto, atau File Manager.
class ScanSourceSheet extends StatelessWidget {
  const ScanSourceSheet({super.key, this.title = 'Pilih Sumber Dokumen'});

  final String title;

  static Future<ScanSourceOption?> show(
    BuildContext context, {
    String title = 'Pilih Sumber Dokumen',
  }) {
    return showModalBottomSheet<ScanSourceOption>(
      context: context,
      showDragHandle: true,
      builder: (_) => ScanSourceSheet(title: title),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.camera_alt_outlined),
              ),
              title: const Text('Kamera'),
              subtitle: const Text('Foto dokumen secara langsung'),
              onTap: () => Navigator.of(context).pop(ScanSourceOption.camera),
            ),
            ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.photo_library_outlined),
              ),
              title: const Text('Galeri Foto'),
              subtitle: const Text('Unggah gambar dari galeri perangkat'),
              onTap: () => Navigator.of(context).pop(ScanSourceOption.gallery),
            ),
            ListTile(
              leading: const CircleAvatar(
                child: Icon(Icons.folder_open_outlined),
              ),
              title: const Text('File Manager'),
              subtitle: const Text('Pilih file gambar dari penyimpanan'),
              onTap: () =>
                  Navigator.of(context).pop(ScanSourceOption.fileManager),
            ),
          ],
        ),
      ),
    );
  }
}
