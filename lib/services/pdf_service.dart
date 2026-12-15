import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:syncfusion_flutter_pdf/pdf.dart' as sf;
import 'image_service.dart';

class ScanPageItem {
  final File file;
  final ScanFilterMode filter;

  const ScanPageItem({
    required this.file,
    this.filter = ScanFilterMode.original,
  });

  ScanPageItem copyWith({ScanFilterMode? filter}) {
    return ScanPageItem(file: file, filter: filter ?? this.filter);
  }
}

/// Pure-Dart offline PDF engine for Creation, Merge, Split, and AES-256 Password Protection.
class PdfService {
  /// Builds a multi-page PDF from ordered images (applying any selected Scan Filter per page).
  static Future<Uint8List> createPdfFromImages({
    required List<ScanPageItem> pages,
    bool addMargin = true,
    void Function(int current, int total)? onProgress,
  }) async {
    final doc = pw.Document(
      creator: 'DocuKit Offline',
      producer: 'DocuKit v1.0',
    );

    for (var i = 0; i < pages.length; i++) {
      onProgress?.call(i + 1, pages.length);
      final item = pages[i];
      final rawBytes = await item.file.readAsBytes();
      final processed = await ImageService.applyScanFilter(rawBytes, item.filter);
      final memImage = pw.MemoryImage(processed);

      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: addMargin ? const pw.EdgeInsets.all(20) : pw.EdgeInsets.zero,
          build: (_) => pw.Center(
            child: pw.Image(memImage, fit: pw.BoxFit.contain),
          ),
        ),
      );
    }

    return doc.save();
  }

  /// Returns page count of a PDF file (throws if encrypted or invalid).
  static Future<int> getPageCount(File pdfFile, {String? password}) async {
    final bytes = await pdfFile.readAsBytes();
    final document = sf.PdfDocument(inputBytes: bytes, password: password);
    final count = document.pages.count;
    document.dispose();
    return count;
  }

  /// Merges multiple PDF files in order into a single new PDF (non-destructive).
  static Future<Uint8List> mergePdfs(List<File> pdfFiles) async {
    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;

    for (final file in pdfFiles) {
      final bytes = await file.readAsBytes();
      final sourceDoc = sf.PdfDocument(inputBytes: bytes);

      for (var i = 0; i < sourceDoc.pages.count; i++) {
        final sourcePage = sourceDoc.pages[i];
        final template = sourcePage.createTemplate();
        outputDoc.pageSettings.size = sourcePage.size;
        outputDoc.pageSettings.orientation = sourcePage.size.width > sourcePage.size.height
            ? sf.PdfPageOrientation.landscape
            : sf.PdfPageOrientation.portrait;
        final newPage = outputDoc.pages.add();
        newPage.graphics.drawPdfTemplate(template, Offset.zero);
      }

      sourceDoc.dispose();
    }

    final result = Uint8List.fromList(await outputDoc.save());
    outputDoc.dispose();
    return result;
  }

  /// Splits / extracts an arbitrary list of 1-based selected pages (e.g. [1, 3, 5, 8]) into a new PDF.
  static Future<Uint8List> splitPdfPages({
    required File sourceFile,
    required List<int> selectedPages,
  }) async {
    final bytes = await sourceFile.readAsBytes();
    final sourceDoc = sf.PdfDocument(inputBytes: bytes);
    final total = sourceDoc.pages.count;

    final validPages = selectedPages
        .where((p) => p >= 1 && p <= total)
        .toSet()
        .toList()
      ..sort();

    if (validPages.isEmpty) {
      sourceDoc.dispose();
      throw Exception('Please select at least 1 valid page.');
    }

    final outputDoc = sf.PdfDocument();
    outputDoc.pageSettings.margins.all = 0;

    for (final pageNum in validPages) {
      final sourcePage = sourceDoc.pages[pageNum - 1];
      final template = sourcePage.createTemplate();
      outputDoc.pageSettings.size = sourcePage.size;
      outputDoc.pageSettings.orientation = sourcePage.size.width > sourcePage.size.height
          ? sf.PdfPageOrientation.landscape
          : sf.PdfPageOrientation.portrait;
      final newPage = outputDoc.pages.add();
      newPage.graphics.drawPdfTemplate(template, Offset.zero);
    }

    sourceDoc.dispose();
    final result = Uint8List.fromList(await outputDoc.save());
    outputDoc.dispose();
    return result;
  }

  /// Splits / extracts a 1-based inclusive page range [startPage..endPage] into a new PDF.
  static Future<Uint8List> splitPdf({
    required File sourceFile,
    required int startPage,
    required int endPage,
  }) async {
    final pages = [for (var i = startPage; i <= endPage; i++) i];
    return splitPdfPages(sourceFile: sourceFile, selectedPages: pages);
  }

  /// Encrypts a PDF with AES-256 password protection (non-destructive new file).
  static Future<Uint8List> protectPdfWithPassword({
    required File sourceFile,
    required String userPassword,
    String? ownerPassword,
  }) async {
    final bytes = await sourceFile.readAsBytes();
    final document = sf.PdfDocument(inputBytes: bytes);

    final security = document.security;
    security.algorithm = sf.PdfEncryptionAlgorithm.aesx256Bit;
    security.userPassword = userPassword;
    security.ownerPassword =
        (ownerPassword != null && ownerPassword.isNotEmpty) ? ownerPassword : userPassword;

    final result = Uint8List.fromList(await document.save());
    document.dispose();
    return result;
  }

  /// Burns normalized (0..1) pen/highlighter strokes directly onto PDF pages and returns a new PDF.
  static Future<Uint8List> saveAnnotatedPdf({
    required File sourceFile,
    required Map<int, List<PdfMarkupStroke>> pageStrokes,
  }) async {
    final bytes = await sourceFile.readAsBytes();
    final document = sf.PdfDocument(inputBytes: bytes);

    for (final entry in pageStrokes.entries) {
      final pageIndex = entry.key;
      if (pageIndex < 0 || pageIndex >= document.pages.count) continue;
      final strokes = entry.value;
      if (strokes.isEmpty) continue;

      final page = document.pages[pageIndex];
      final size = page.getClientSize();
      final graphics = page.graphics;

      for (final stroke in strokes) {
        if (stroke.normalizedPoints.length < 2) continue;
        graphics.save();
        graphics.setTransparency(stroke.opacity);
        final pen = sf.PdfPen(
          sf.PdfColor(stroke.r, stroke.g, stroke.b),
          width: stroke.pdfStrokeWidth,
        );
        pen.lineCap = sf.PdfLineCap.round;
        pen.lineJoin = sf.PdfLineJoin.round;

        for (var i = 0; i < stroke.normalizedPoints.length - 1; i++) {
          final p1 = stroke.normalizedPoints[i];
          final p2 = stroke.normalizedPoints[i + 1];
          graphics.drawLine(
            pen,
            Offset(p1.dx * size.width, p1.dy * size.height),
            Offset(p2.dx * size.width, p2.dy * size.height),
          );
        }
        graphics.restore();
      }
    }

    final result = Uint8List.fromList(await document.save());
    document.dispose();
    return result;
  }
}

class PdfMarkupStroke {
  final List<Offset> normalizedPoints;
  final int r;
  final int g;
  final int b;
  final double opacity;
  final double pdfStrokeWidth;

  const PdfMarkupStroke({
    required this.normalizedPoints,
    required this.r,
    required this.g,
    required this.b,
    required this.opacity,
    required this.pdfStrokeWidth,
  });
}
