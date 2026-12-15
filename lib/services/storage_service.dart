import 'dart:io';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class DocuFile {
  final File file;
  final String name;
  final int sizeBytes;
  final DateTime modifiedAt;
  final String extension;

  const DocuFile({
    required this.file,
    required this.name,
    required this.sizeBytes,
    required this.modifiedAt,
    required this.extension,
  });

  bool get isPdf => extension == '.pdf';

  String get formattedSize => formatBytes(sizeBytes);

  String get formattedDate {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final fileDay = DateTime(modifiedAt.year, modifiedAt.month, modifiedAt.day);
    final diff = today.difference(fileDay).inDays;

    if (diff == 0) {
      return 'Today, ${DateFormat('h:mm a').format(modifiedAt)}';
    } else if (diff == 1) {
      return 'Yesterday';
    } else if (diff < 7) {
      return DateFormat('EEE, h:mm a').format(modifiedAt);
    }
    return DateFormat('MMM d, yyyy').format(modifiedAt);
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

/// Manages saving to public phone Downloads/DocuKit (via Android MediaStore)
/// and scanning DocuKit_Output via dart:io for instant Recent Documents.
class StorageService {
  static const String _folderName = 'DocuKit_Output';
  static const MethodChannel _downloadsChannel =
      MethodChannel('com.docukit.docukit/downloads');

  static Future<Directory> getOutputDirectory() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final outputDir = Directory(p.join(baseDir.path, _folderName));
    if (!await outputDir.exists()) {
      await outputDir.create(recursive: true);
    }
    return outputDir;
  }

  /// Scans DocuKit_Output with dart:io and returns files sorted newest-first.
  static Future<List<DocuFile>> listRecentFiles() async {
    final dir = await getOutputDirectory();
    if (!await dir.exists()) return [];

    final supported = {'.pdf', '.jpg', '.jpeg', '.png'};
    final entities = await dir.list().toList();
    final List<DocuFile> results = [];

    for (final entity in entities) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      if (!supported.contains(ext)) continue;

      final name = p.basename(entity.path);
      try {
        final stat = await entity.stat();
        results.add(
          DocuFile(
            file: entity,
            name: name,
            sizeBytes: stat.size,
            modifiedAt: stat.modified,
            extension: ext,
          ),
        );
      } catch (_) {
        // Skip unreadable entries gracefully
      }
    }

    results.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return results;
  }

  /// Saves to phone's public Downloads/DocuKit AND keeps a local copy in DocuKit_Output.
  static Future<File> saveBytes({
    required Uint8List bytes,
    required String baseName,
    required String extension,
  }) async {
    final dir = await getOutputDirectory();
    final cleanBase = baseName
        .replaceAll(RegExp(r'[^\w\- ]+'), '_')
        .trim()
        .replaceAll(RegExp(r'\s+'), '_');
    final safeBase = cleanBase.isEmpty
        ? 'DocuKit_${DateTime.now().millisecondsSinceEpoch}'
        : cleanBase;
    final normalizedExt = extension.startsWith('.') ? extension : '.$extension';

    var target = File(p.join(dir.path, '$safeBase$normalizedExt'));
    var counter = 1;
    while (await target.exists()) {
      target = File(p.join(dir.path, '${safeBase}_$counter$normalizedExt'));
      counter++;
    }

    await target.writeAsBytes(bytes, flush: true);

    // Export directly to Android public Downloads/DocuKit via MediaStore
    if (Platform.isAndroid) {
      final fileName = p.basename(target.path);
      final mimeType = normalizedExt.toLowerCase() == '.pdf'
          ? 'application/pdf'
          : normalizedExt.toLowerCase() == '.png'
              ? 'image/png'
              : 'image/jpeg';
      try {
        await _downloadsChannel.invokeMethod('saveToDownloads', {
          'bytes': bytes,
          'fileName': fileName,
          'mimeType': mimeType,
        });
      } catch (_) {
        // Fallback: local DocuKit_Output copy is already saved safely
      }
    }

    return target;
  }

  static Future<void> shareFile(File file, {String? text}) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path)],
        text: text ?? 'Shared via DocuKit',
      ),
    );
  }

  static Future<void> deleteFile(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }

  static Future<void> clearAllFiles() async {
    final files = await listRecentFiles();
    for (final f in files) {
      await deleteFile(f.file);
    }
  }

  static Future<File?> renameFile(File file, String newBaseName) async {
    final ext = p.extension(file.path);
    final dir = file.parent.path;
    final clean = newBaseName.replaceAll(RegExp(r'[^\w\- ]+'), '_').trim();
    if (clean.isEmpty) return null;
    final newPath = p.join(dir, '$clean$ext');
    if (await File(newPath).exists()) return null;
    return file.rename(newPath);
  }
}
