import 'package:camscanner_app/widgets/camera_loading_overlay.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('import loading takes precedence over camera initialization',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            CameraLoadingOverlay(isImporting: true, isInitializing: true),
          ],
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Memuat gambar...'), findsOneWidget);
  });

  testWidgets('camera initialization shows one spinner when not importing',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            CameraLoadingOverlay(isImporting: false, isInitializing: true),
          ],
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('Memuat gambar...'), findsNothing);
  });

  testWidgets('ready camera has no loading indicator', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Stack(
          children: [
            CameraLoadingOverlay(isImporting: false, isInitializing: false),
          ],
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
