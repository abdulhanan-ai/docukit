import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:xml/xml.dart';

class DocxBlock {
  final String text;
  final bool isHeading;
  final bool isBold;
  final bool isBullet;
  final List<List<String>>? tableRows;
  final Uint8List? imageBytes;

  const DocxBlock({
    this.text = '',
    this.isHeading = false,
    this.isBold = false,
    this.isBullet = false,
    this.tableRows,
    this.imageBytes,
  });
}

class PptxSlide {
  final int slideNumber;
  final String title;
  final List<String> lines;
  final List<Uint8List> images;

  const PptxSlide({
    required this.slideNumber,
    required this.title,
    required this.lines,
    required this.images,
  });
}

/// Ultra-fast 100% offline DOCX & PPTX parser running in background Isolates via compute().
class OfficeService {
  static Future<List<DocxBlock>> parseDocx(File file) async {
    final bytes = await file.readAsBytes();
    return compute(_parseDocxIsolate, bytes);
  }

  static Future<List<PptxSlide>> parsePptx(File file) async {
    final bytes = await file.readAsBytes();
    return compute(_parsePptxIsolate, bytes);
  }

  static List<DocxBlock> _parseDocxIsolate(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final docEntry = archive.findFile('word/document.xml');
    if (docEntry == null) {
      throw Exception('Invalid DOCX file: word/document.xml not found.');
    }

    // Map relationship IDs -> embedded image bytes
    final Map<String, Uint8List> relImages = {};
    final relsEntry = archive.findFile('word/_rels/document.xml.rels');
    if (relsEntry != null) {
      try {
        final relsXml = XmlDocument.parse(utf8.decode(relsEntry.content as List<int>, allowMalformed: true));
        for (final rel in relsXml.findAllElements('Relationship')) {
          final id = rel.getAttribute('Id');
          final target = rel.getAttribute('Target');
          if (id != null && target != null && target.startsWith('media/')) {
            final mediaFile = archive.findFile('word/$target');
            if (mediaFile != null) {
              relImages[id] = Uint8List.fromList(mediaFile.content as List<int>);
            }
          }
        }
      } catch (_) {}
    }

    final xmlStr = utf8.decode(docEntry.content as List<int>, allowMalformed: true);
    final xmlDoc = XmlDocument.parse(xmlStr);
    final body = xmlDoc.findAllElements('w:body').firstOrNull ?? xmlDoc.rootElement;
    final List<DocxBlock> blocks = [];

    for (final child in body.childElements) {
      final tag = child.name.local;
      if (tag == 'p') {
        // Check embedded images inside paragraph
        for (final blip in child.descendants.whereType<XmlElement>().where((e) => e.name.local == 'blip')) {
          final embedId = blip.getAttribute('r:embed') ??
              blip.attributes.where((a) => a.name.local == 'embed').firstOrNull?.value;
          if (embedId != null && relImages.containsKey(embedId)) {
            blocks.add(DocxBlock(imageBytes: relImages[embedId]));
          }
        }

        final buffer = StringBuffer();
        bool hasBold = false;
        for (final node in child.descendants.whereType<XmlElement>()) {
          if (node.name.local == 't') {
            buffer.write(node.innerText);
          } else if (node.name.local == 'br') {
            buffer.write('\n');
          } else if (node.name.local == 'b') {
            hasBold = true;
          }
        }

        final text = buffer.toString().trim();
        if (text.isEmpty) continue;

        final pStyle = child
            .descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 'pStyle')
            .firstOrNull
            ?.getAttribute('w:val') ??
            '';
        final isHeading = pStyle.toLowerCase().contains('heading') ||
            pStyle.toLowerCase().contains('title');
        final isBullet = child
            .descendants
            .whereType<XmlElement>()
            .any((e) => e.name.local == 'numPr');

        blocks.add(
          DocxBlock(
            text: text,
            isHeading: isHeading,
            isBold: hasBold || isHeading,
            isBullet: isBullet,
          ),
        );
      } else if (tag == 'tbl') {
        final List<List<String>> rows = [];
        for (final tr in child.childElements.where((e) => e.name.local == 'tr')) {
          final List<String> cells = [];
          for (final tc in tr.childElements.where((e) => e.name.local == 'tc')) {
            final cellText = tc
                .descendants
                .whereType<XmlElement>()
                .where((e) => e.name.local == 't')
                .map((e) => e.innerText)
                .join(' ')
                .trim();
            cells.add(cellText);
          }
          if (cells.isNotEmpty) rows.add(cells);
        }
        if (rows.isNotEmpty) {
          blocks.add(DocxBlock(tableRows: rows));
        }
      }
    }

    return blocks;
  }

  static List<PptxSlide> _parsePptxIsolate(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final slidePattern = RegExp(r'^ppt/slides/slide(\d+)\.xml$');

    final slideEntries = archive.files
        .where((f) => slidePattern.hasMatch(f.name))
        .toList()
      ..sort((a, b) {
        final na = int.parse(slidePattern.firstMatch(a.name)!.group(1)!);
        final nb = int.parse(slidePattern.firstMatch(b.name)!.group(1)!);
        return na.compareTo(nb);
      });

    if (slideEntries.isEmpty) {
      throw Exception('No slides found in this PPTX file.');
    }

    final List<PptxSlide> slides = [];

    for (final entry in slideEntries) {
      final num = int.parse(slidePattern.firstMatch(entry.name)!.group(1)!);
      final xmlStr = utf8.decode(entry.content as List<int>, allowMalformed: true);
      final xmlDoc = XmlDocument.parse(xmlStr);

      final List<String> paragraphs = [];
      for (final pElem in xmlDoc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'p')) {
        final text = pElem
            .descendants
            .whereType<XmlElement>()
            .where((e) => e.name.local == 't')
            .map((e) => e.innerText)
            .join()
            .trim();
        if (text.isNotEmpty) {
          paragraphs.add(text);
        }
      }

      // Extract slide images from slideN.xml.rels
      final List<Uint8List> slideImages = [];
      final relsPath = 'ppt/slides/_rels/slide$num.xml.rels';
      final relsEntry = archive.findFile(relsPath);
      if (relsEntry != null) {
        try {
          final relsXml = XmlDocument.parse(
            utf8.decode(relsEntry.content as List<int>, allowMalformed: true),
          );
          for (final rel in relsXml.findAllElements('Relationship')) {
            final target = rel.getAttribute('Target') ?? '';
            if (target.contains('media/')) {
              final normalized = p.posix.normalize(p.posix.join('ppt/slides', target));
              final imgFile = archive.findFile(normalized);
              if (imgFile != null) {
                final ext = p.extension(normalized).toLowerCase();
                if ({'.png', '.jpg', '.jpeg', '.webp'}.contains(ext)) {
                  slideImages.add(Uint8List.fromList(imgFile.content as List<int>));
                }
              }
            }
          }
        } catch (_) {}
      }

      final title = paragraphs.isNotEmpty ? paragraphs.first : 'Slide $num';
      final bodyLines = paragraphs.length > 1 ? paragraphs.sublist(1) : <String>[];

      slides.add(
        PptxSlide(
          slideNumber: num,
          title: title,
          lines: bodyLines,
          images: slideImages,
        ),
      );
    }

    return slides;
  }

  /// Exports parsed DOCX blocks to a clean offline PDF.
  static Future<Uint8List> exportDocxToPdf(String title, List<DocxBlock> blocks) async {
    final doc = pw.Document();
    final List<pw.Widget> widgets = [];

    for (final b in blocks) {
      if (b.imageBytes != null) {
        try {
          widgets.add(
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 8),
              child: pw.Center(
                child: pw.Image(pw.MemoryImage(b.imageBytes!), height: 220, fit: pw.BoxFit.contain),
              ),
            ),
          );
        } catch (_) {}
      } else if (b.tableRows != null && b.tableRows!.isNotEmpty) {
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 8),
            child: pw.TableHelper.fromTextArray(
              data: b.tableRows!,
              cellStyle: const pw.TextStyle(fontSize: 10),
            ),
          ),
        );
      } else if (b.text.isNotEmpty) {
        widgets.add(
          pw.Padding(
            padding: pw.EdgeInsets.only(bottom: b.isHeading ? 10 : 6),
            child: pw.Text(
              b.isBullet ? '• ${b.text}' : b.text,
              style: pw.TextStyle(
                fontSize: b.isHeading ? 16 : 11.5,
                fontWeight: b.isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
              ),
            ),
          ),
        );
      }
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (_) => widgets.isEmpty ? [pw.Text(title)] : widgets,
      ),
    );
    return doc.save();
  }

  /// Exports parsed PPTX slides to a clean landscape presentation PDF.
  static Future<Uint8List> exportPptxToPdf(List<PptxSlide> slides) async {
    final doc = pw.Document();
    for (final s in slides) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(28),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'Slide ${s.slideNumber} — ${s.title}',
                style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
              ),
              pw.Divider(),
              pw.SizedBox(height: 8),
              ...s.lines.map(
                (line) => pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 6),
                  child: pw.Text('• $line', style: const pw.TextStyle(fontSize: 12)),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }
}
