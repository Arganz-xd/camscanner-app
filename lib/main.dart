import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/document_storage_service.dart';
import 'services/export_service.dart';
import 'services/image_import_service.dart';
import 'services/permission_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(CamScannerApp());
}

/// Root widget aplikasi CamScanner.
class CamScannerApp extends StatelessWidget {
  CamScannerApp({
    super.key,
    DocumentStorageService? storageService,
    PermissionService? permissionService,
    ExportService? exportService,
    ImageImportService? imageImportService,
  })  : storageService = storageService ?? DocumentStorageService(),
        permissionService = permissionService ?? const PermissionService(),
        exportService = exportService ??
            ExportService(
              permissionService: permissionService ?? const PermissionService(),
            ),
        imageImportService = imageImportService ?? ImageImportService();

  final DocumentStorageService storageService;
  final PermissionService permissionService;
  final ExportService exportService;
  final ImageImportService imageImportService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CamScanner App',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00897B),
          brightness: Brightness.light,
        ),
      ),
      home: HomeScreen(
        storageService: storageService,
        permissionService: permissionService,
        exportService: exportService,
        imageImportService: imageImportService,
      ),
    );
  }
}
