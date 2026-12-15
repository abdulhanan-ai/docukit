import 'dart:io';
import 'package:flutter/services.dart';

/// Fast, low-RAM native Android PdfRenderer bridge (0 MB Dart PDF copy, handles 500+ page PDFs!).
class NativePdfService {
  static const MethodChannel _channel = MethodChannel('com.docukit.docukit/pdf');

  static Future<int> getPageCount(File file) async {
    final count = await _channel.invokeMethod<int>('getPageCount', {
      'filePath': file.path,
    });
    return count ?? 0;
  }

  static Future<Uint8List?> renderPage({
    required File file,
    required int pageIndex,
    int targetWidth = 1080,
    int quality = 85,
  }) async {
    return _channel.invokeMethod<Uint8List>('renderPage', {
      'filePath': file.path,
      'pageIndex': pageIndex,
      'targetWidth': targetWidth,
      'quality': quality,
    });
  }

  static Future<void> closePdf() async {
    try {
      await _channel.invokeMethod('closePdf');
    } catch (_) {}
  }
}
