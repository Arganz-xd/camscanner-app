import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset;

import 'package:image/image.dart' as img;
import 'package:opencv_dart/opencv_dart.dart' as cv;

import '../models/scanned_document.dart';

/// Hasil deteksi tepi dokumen berisi 4 sudut ternormalisasi (0.0 .. 1.0)
/// dengan urutan: [topLeft, topRight, bottomRight, bottomLeft].
class DetectedDocumentBounds {
  const DetectedDocumentBounds({
    required this.corners,
    required this.imageWidth,
    required this.imageHeight,
    required this.detectedAutomatically,
  });

  final List<Offset> corners;
  final int imageWidth;
  final int imageHeight;
  final bool detectedAutomatically;

  static List<Offset> defaultCorners() => const [
        Offset(0.1, 0.1),
        Offset(0.9, 0.1),
        Offset(0.9, 0.9),
        Offset(0.1, 0.9),
      ];
}

/// Service pemrosesan citra dokumen menggunakan `opencv_dart` dan `image`
/// yang dijalankan secara asynchronous di Isolate terpisah agar UI tetap responsif.
class ImageProcessingService {
  const ImageProcessingService();

  /// Mengurutkan 4 titik sudut menjadi [topLeft, topRight, bottomRight, bottomLeft].
  static List<Offset> orderCorners(List<Offset> points) {
    if (points.length != 4) {
      return DetectedDocumentBounds.defaultCorners();
    }

    final sortedBySum = [...points]
      ..sort((a, b) => (a.dx + a.dy).compareTo(b.dx + b.dy));
    final topLeft = sortedBySum.first;
    final bottomRight = sortedBySum.last;

    final remaining = points
        .where((p) => p != topLeft && p != bottomRight)
        .toList();
    if (remaining.length != 2) {
      return DetectedDocumentBounds.defaultCorners();
    }

    // Titik dengan (dy - dx) lebih kecil adalah topRight, yang lebih besar bottomLeft.
    remaining.sort((a, b) => (a.dy - a.dx).compareTo(b.dy - b.dx));
    final topRight = remaining.first;
    final bottomLeft = remaining.last;

    return [topLeft, topRight, bottomRight, bottomLeft];
  }

  /// Menormalisasi orientasi EXIF foto kamera agar sesuai tampilan layar.
  Future<Uint8List> bakeExifOrientation(String imagePath) async {
    return Isolate.run(() {
      final bytes = File(imagePath).readAsBytesSync();
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return bytes;
      final baked = img.bakeOrientation(decoded);
      return Uint8List.fromList(img.encodeJpg(baked, quality: 92));
    });
  }

  /// Mendeteksi 4 sudut dokumen dari file gambar secara otomatis.
  /// Mengembalikan koordinat ternormalisasi 0..1; fallback ke kotak default jika gagal.
  Future<DetectedDocumentBounds> detectDocumentCorners(String imagePath) async {
    return Isolate.run(() {
      final bytes = File(imagePath).readAsBytesSync();
      final src = cv.imdecode(bytes, cv.IMREAD_COLOR);
      if (src.isEmpty) {
        src.dispose();
        return DetectedDocumentBounds(
          corners: DetectedDocumentBounds.defaultCorners(),
          imageWidth: 1000,
          imageHeight: 1400,
          detectedAutomatically: false,
        );
      }

      final origW = src.cols;
      final origH = src.rows;
      const targetMaxWidth = 800.0;
      final scale = origW > targetMaxWidth ? targetMaxWidth / origW : 1.0;
      final resizedW = math.max(1, (origW * scale).round());
      final resizedH = math.max(1, (origH * scale).round());

      cv.Mat? resized;
      cv.Mat? gray;
      cv.Mat? blurred;
      cv.Mat? edged;
      cv.Contours? contours;
      cv.VecVec4i? hierarchy;

      try {
        resized = scale < 1.0
            ? cv.resize(src, (resizedW, resizedH))
            : src.clone();
        gray = cv.cvtColor(resized, cv.COLOR_BGR2GRAY);
        blurred = cv.gaussianBlur(gray, (5, 5), 0);
        edged = cv.canny(blurred, 60, 180);

        final (foundContours, foundHierarchy) = cv.findContours(
          edged,
          cv.RETR_LIST,
          cv.CHAIN_APPROX_SIMPLE,
        );
        contours = foundContours;
        hierarchy = foundHierarchy;

        final imageArea = resizedW * resizedH;
        double bestArea = 0;
        List<Offset>? bestQuad;

        for (var i = 0; i < contours.length; i++) {
          final contour = contours[i];
          final area = cv.contourArea(contour);
          if (area < imageArea * 0.12) continue;

          final peri = cv.arcLength(contour, true);
          final approx = cv.approxPolyDP(contour, 0.02 * peri, true);
          try {
            if (approx.length == 4 && area > bestArea) {
              bestArea = area;
              bestQuad = List.generate(4, (idx) {
                final pt = approx[idx];
                return Offset(
                  (pt.x / resizedW).clamp(0.0, 1.0),
                  (pt.y / resizedH).clamp(0.0, 1.0),
                );
              });
            }
          } finally {
            approx.dispose();
          }
        }

        if (bestQuad != null) {
          return DetectedDocumentBounds(
            corners: orderCorners(bestQuad),
            imageWidth: origW,
            imageHeight: origH,
            detectedAutomatically: true,
          );
        }

        return DetectedDocumentBounds(
          corners: DetectedDocumentBounds.defaultCorners(),
          imageWidth: origW,
          imageHeight: origH,
          detectedAutomatically: false,
        );
      } finally {
        contours?.dispose();
        hierarchy?.dispose();
        edged?.dispose();
        blurred?.dispose();
        gray?.dispose();
        resized?.dispose();
        src.dispose();
      }
    });
  }

  /// Melakukan crop transformasi perspektif berdasarkan 4 sudut ternormalisasi
  /// dan memutar gambar kelipatan 90° searah jarum jam jika diperlukan.
  Future<Uint8List> cropPerspectiveAndRotate({
    required String imagePath,
    required List<Offset> normalizedCorners,
    int rotationQuarterTurns = 0,
  }) async {
    final ordered = orderCorners(normalizedCorners);
    final quarterTurns = ((rotationQuarterTurns % 4) + 4) % 4;

    return Isolate.run(() {
      final bytes = File(imagePath).readAsBytesSync();
      final src = cv.imdecode(bytes, cv.IMREAD_COLOR);
      if (src.isEmpty) {
        src.dispose();
        throw StateError('Gagal membaca gambar untuk proses crop.');
      }

      cv.Mat? transform;
      cv.Mat? warped;
      cv.Mat? rotated;
      cv.VecPoint2f? srcPts;
      cv.VecPoint2f? dstPts;

      try {
        final w = src.cols.toDouble();
        final h = src.rows.toDouble();

        final tl = Offset(ordered[0].dx * w, ordered[0].dy * h);
        final tr = Offset(ordered[1].dx * w, ordered[1].dy * h);
        final br = Offset(ordered[2].dx * w, ordered[2].dy * h);
        final bl = Offset(ordered[3].dx * w, ordered[3].dy * h);

        final widthTop = (tr - tl).distance;
        final widthBottom = (br - bl).distance;
        final maxWidth = math.max(widthTop, widthBottom).round().clamp(1, 8000);

        final heightRight = (br - tr).distance;
        final heightLeft = (bl - tl).distance;
        final maxHeight = math.max(heightRight, heightLeft).round().clamp(1, 8000);

        srcPts = cv.VecPoint2f.fromList([
          cv.Point2f(tl.dx, tl.dy),
          cv.Point2f(tr.dx, tr.dy),
          cv.Point2f(br.dx, br.dy),
          cv.Point2f(bl.dx, bl.dy),
        ]);
        dstPts = cv.VecPoint2f.fromList([
          cv.Point2f(0, 0),
          cv.Point2f(maxWidth - 1.0, 0),
          cv.Point2f(maxWidth - 1.0, maxHeight - 1.0),
          cv.Point2f(0, maxHeight - 1.0),
        ]);

        transform = cv.getPerspectiveTransform2f(srcPts, dstPts);
        warped = cv.warpPerspective(src, transform, (maxWidth, maxHeight));

        cv.Mat outputMat = warped;
        if (quarterTurns > 0) {
          cv.Mat current = warped;
          for (var i = 0; i < quarterTurns; i++) {
            final next = cv.rotate(current, cv.ROTATE_90_CLOCKWISE);
            if (!identical(current, warped)) {
              current.dispose();
            }
            current = next;
          }
          rotated = current;
          outputMat = rotated;
        }

        final (success, encoded) = cv.imencode('.jpg', outputMat);
        if (!success) {
          throw StateError('Gagal mengodekan hasil crop gambar.');
        }
        return encoded;
      } finally {
        rotated?.dispose();
        warped?.dispose();
        transform?.dispose();
        srcPts?.dispose();
        dstPts?.dispose();
        src.dispose();
      }
    });
  }

  /// Menerapkan preset filter peningkatan dokumen pada bytes gambar hasil crop.
  Future<Uint8List> applyFilter({
    required Uint8List sourceBytes,
    required ScanFilter filter,
  }) async {
    if (filter == ScanFilter.original) {
      return sourceBytes;
    }

    return Isolate.run(() {
      final src = cv.imdecode(sourceBytes, cv.IMREAD_COLOR);
      if (src.isEmpty) {
        src.dispose();
        throw StateError('Gagal membaca gambar untuk penerapan filter.');
      }

      cv.Mat? gray;
      cv.Mat? processed;

      try {
        switch (filter) {
          case ScanFilter.original:
            return sourceBytes;
          case ScanFilter.magicColor:
            // Tingkatkan kontras & kecerahan agar teks dan warna dokumen lebih tajam.
            processed = cv.convertScaleAbs(src, alpha: 1.32, beta: 14);
            break;
          case ScanFilter.grayscale:
            gray = cv.cvtColor(src, cv.COLOR_BGR2GRAY);
            processed = cv.convertScaleAbs(gray, alpha: 1.2, beta: 8);
            break;
          case ScanFilter.blackAndWhite:
            gray = cv.cvtColor(src, cv.COLOR_BGR2GRAY);
            processed = cv.adaptiveThreshold(
              gray,
              255,
              cv.ADAPTIVE_THRESH_GAUSSIAN_C,
              cv.THRESH_BINARY,
              21,
              10,
            );
            break;
        }

        final (success, encoded) = cv.imencode('.jpg', processed);
        if (!success) {
          throw StateError('Gagal mengodekan gambar hasil filter.');
        }
        return encoded;
      } finally {
        processed?.dispose();
        gray?.dispose();
        src.dispose();
      }
    });
  }

  /// Memutar bytes gambar 90° menggunakan package `image` (helper ringan lintas platform).
  Future<Uint8List> rotateImageBytes(Uint8List bytes, int degrees) async {
    return Isolate.run(() {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return bytes;
      final rotated = img.copyRotate(decoded, angle: degrees);
      return Uint8List.fromList(img.encodeJpg(rotated, quality: 92));
    });
  }
}
