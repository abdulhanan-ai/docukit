import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

enum ScanFilterMode {
  original,
  highContrast,
  blackAndWhite,
}

enum ResolutionPreset {
  original,
  hd1920,
  medium1280,
}

enum OutputFormat {
  jpeg,
  pdf,
}

class ImageInfoResult {
  final int width;
  final int height;
  final int sizeBytes;

  const ImageInfoResult({
    required this.width,
    required this.height,
    required this.sizeBytes,
  });
}

class CompressRequest {
  final Uint8List sourceBytes;
  final int quality;
  final ResolutionPreset resolution;
  final OutputFormat format;

  const CompressRequest({
    required this.sourceBytes,
    required this.quality,
    required this.resolution,
    required this.format,
  });
}

class FilterRequest {
  final Uint8List sourceBytes;
  final ScanFilterMode mode;

  const FilterRequest({
    required this.sourceBytes,
    required this.mode,
  });
}

/// Pure-Dart offline image processing service (runs heavy work in isolates via compute()).
class ImageService {
  static Future<ImageInfoResult> inspectImage(File file) async {
    final bytes = await file.readAsBytes();
    final size = bytes.length;
    final dims = await compute(_decodeDimensions, bytes);
    return ImageInfoResult(
      width: dims.$1,
      height: dims.$2,
      sizeBytes: size,
    );
  }

  static (int, int) _decodeDimensions(Uint8List bytes) {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return (0, 0);
    return (decoded.width, decoded.height);
  }

  /// Applies optional Document Scan Filter (Original / High-Contrast / B&W) off the UI thread.
  static Future<Uint8List> applyScanFilter(
    Uint8List sourceBytes,
    ScanFilterMode mode,
  ) async {
    if (mode == ScanFilterMode.original) return sourceBytes;
    return compute(_applyFilterIsolate, FilterRequest(sourceBytes: sourceBytes, mode: mode));
  }

  static Uint8List _applyFilterIsolate(FilterRequest req) {
    final decoded = img.decodeImage(req.sourceBytes);
    if (decoded == null) return req.sourceBytes;

    // Limit max dimension for fast, crisp document scans
    img.Image working = decoded;
    if (working.width > 2000 || working.height > 2000) {
      working = working.width >= working.height
          ? img.copyResize(working, width: 2000)
          : img.copyResize(working, height: 2000);
    }

    if (req.mode == ScanFilterMode.highContrast) {
      // Crisp document enhancement: boost contrast + slight brightness + sharpen
      working = img.adjustColor(
        working,
        contrast: 1.45,
        brightness: 1.08,
        saturation: 0.85,
      );
    } else if (req.mode == ScanFilterMode.blackAndWhite) {
      // Classic B&W document scanner look (high-contrast grayscale)
      working = img.grayscale(working);
      working = img.adjustColor(
        working,
        contrast: 1.75,
        brightness: 1.12,
      );
      // Push light paper background closer to crisp white
      for (final pixel in working) {
        final luma = pixel.r.toInt();
        if (luma > 185) {
          pixel.r = 255;
          pixel.g = 255;
          pixel.b = 255;
        } else if (luma < 65) {
          pixel.r = 15;
          pixel.g = 15;
          pixel.b = 15;
        }
      }
    }

    return Uint8List.fromList(img.encodeJpg(working, quality: 88));
  }

  /// Compresses an image with quality & resolution preset (outputs JPEG or single-page PDF).
  static Future<Uint8List> compressImage({
    required Uint8List sourceBytes,
    required int quality,
    required ResolutionPreset resolution,
    required OutputFormat format,
  }) async {
    final jpegBytes = await compute(
      _compressJpegIsolate,
      CompressRequest(
        sourceBytes: sourceBytes,
        quality: quality.clamp(10, 95),
        resolution: resolution,
        format: format,
      ),
    );

    if (format == OutputFormat.jpeg) {
      return jpegBytes;
    }

    // Wrap compressed JPEG cleanly into a single-page PDF
    final doc = pw.Document();
    final pdfImg = pw.MemoryImage(jpegBytes);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(16),
        build: (_) => pw.Center(
          child: pw.Image(pdfImg, fit: pw.BoxFit.contain),
        ),
      ),
    );
    return doc.save();
  }

  static Uint8List _compressJpegIsolate(CompressRequest req) {
    final decoded = img.decodeImage(req.sourceBytes);
    if (decoded == null) {
      throw Exception('Unable to decode image. File may be corrupted or unsupported.');
    }

    img.Image working = decoded;
    int? maxDim;
    if (req.resolution == ResolutionPreset.hd1920) {
      maxDim = 1920;
    } else if (req.resolution == ResolutionPreset.medium1280) {
      maxDim = 1280;
    }

    if (maxDim != null && (working.width > maxDim || working.height > maxDim)) {
      working = working.width >= working.height
          ? img.copyResize(working, width: maxDim, interpolation: img.Interpolation.cubic)
          : img.copyResize(working, height: maxDim, interpolation: img.Interpolation.cubic);
    }

    // Subtle clarity & sharpness enhancement so compressed images look crisper than original
    working = img.adjustColor(
      working,
      contrast: 1.07,
      saturation: 1.05,
    );
    working = img.convolution(
      working,
      filter: [
        0, -0.35, 0,
        -0.35, 2.4, -0.35,
        0, -0.35, 0,
      ],
      div: 1,
    );

    return Uint8List.fromList(img.encodeJpg(working, quality: req.quality));
  }
}
