import 'package:material_ui/material_ui.dart';

/// CustomPainter untuk menggambar area crop poligon dan 4 pegangan sudut dokumen.
class CornerCropPainter extends CustomPainter {
  const CornerCropPainter({
    required this.corners,
    required this.activeIndex,
    required this.primaryColor,
  });

  /// Koordinat 4 sudut dalam satuan pixel relatif terhadap ukuran widget gambar.
  final List<Offset> corners;
  final int? activeIndex;
  final Color primaryColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (corners.length != 4) return;

    // Lapisan gelap di luar area poligon dokumen.
    final fullRect = Offset.zero & size;
    final quadPath = Path()
      ..moveTo(corners[0].dx, corners[0].dy)
      ..lineTo(corners[1].dx, corners[1].dy)
      ..lineTo(corners[2].dx, corners[2].dy)
      ..lineTo(corners[3].dx, corners[3].dy)
      ..close();

    final overlayPath = Path.combine(
      PathOperation.difference,
      Path()..addRect(fullRect),
      quadPath,
    );

    canvas.drawPath(
      overlayPath,
      Paint()..color = Colors.black.withValues(alpha: 0.55),
    );

    // Garis tepi dokumen.
    canvas.drawPath(
      quadPath,
      Paint()
        ..color = primaryColor
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke,
    );

    // Titik pegangan di 4 sudut.
    for (var i = 0; i < 4; i++) {
      final isActive = i == activeIndex;
      final radius = isActive ? 15.0 : 12.0;

      canvas.drawCircle(
        corners[i],
        radius,
        Paint()..color = isActive ? Colors.amber : primaryColor,
      );
      canvas.drawCircle(
        corners[i],
        radius - 3.5,
        Paint()..color = Colors.white,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CornerCropPainter oldDelegate) {
    return oldDelegate.corners != corners ||
        oldDelegate.activeIndex != activeIndex ||
        oldDelegate.primaryColor != primaryColor;
  }
}
