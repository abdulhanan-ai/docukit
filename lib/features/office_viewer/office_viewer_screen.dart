import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../services/office_service.dart';
import '../../services/storage_service.dart';

class OfficeViewerScreen extends StatefulWidget {
  final File file;

  const OfficeViewerScreen({super.key, required this.file});

  @override
  State<OfficeViewerScreen> createState() => _OfficeViewerScreenState();
}

class _OfficeViewerScreenState extends State<OfficeViewerScreen> {
  bool _loading = true;
  bool _exporting = false;
  String? _error;

  bool get _isPptx => p.extension(widget.file.path).toLowerCase() == '.pptx';

  List<DocxBlock> _docxBlocks = [];
  List<PptxSlide> _pptxSlides = [];
  double _fontScale = 1.0;

  @override
  void initState() {
    super.initState();
    _loadFile();
  }

  Future<void> _loadFile() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      if (_isPptx) {
        final slides = await OfficeService.parsePptx(widget.file);
        if (!mounted) return;
        setState(() {
          _pptxSlides = slides;
          _loading = false;
        });
      } else {
        final blocks = await OfficeService.parseDocx(widget.file);
        if (!mounted) return;
        setState(() {
          _docxBlocks = blocks;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to open file: $e';
      });
    }
  }

  Future<void> _exportToPdf() async {
    setState(() => _exporting = true);
    try {
      final base = p.basenameWithoutExtension(widget.file.path);
      final bytes = _isPptx
          ? await OfficeService.exportPptxToPdf(_pptxSlides)
          : await OfficeService.exportDocxToPdf(base, _docxBlocks);

      final saved = await StorageService.saveBytes(
        bytes: bytes,
        baseName: base,
        extension: '.pdf',
      );
      if (!mounted) return;
      setState(() => _exporting = false);
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF saved to Downloads/DocuKit (${p.basename(saved.path)})'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => StorageService.shareFile(saved),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _exporting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final name = p.basename(widget.file.path);

    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (!_loading && _error == null) ...[
            if (!_isPptx) ...[
              IconButton(
                tooltip: 'Smaller Text',
                icon: const Icon(Icons.text_decrease_rounded, size: 20),
                onPressed: () => setState(() => _fontScale = (_fontScale - 0.1).clamp(0.8, 1.6)),
              ),
              IconButton(
                tooltip: 'Larger Text',
                icon: const Icon(Icons.text_increase_rounded, size: 20),
                onPressed: () => setState(() => _fontScale = (_fontScale + 0.1).clamp(0.8, 1.6)),
              ),
            ],
            IconButton(
              tooltip: 'Export as PDF',
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined),
              onPressed: _exporting ? null : _exportToPdf,
            ),
            IconButton(
              tooltip: 'Share',
              icon: const Icon(Icons.share_rounded),
              onPressed: () => StorageService.shareFile(widget.file),
            ),
          ],
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(strokeWidth: 2.4),
                    SizedBox(height: 12),
                    Text('Rendering document...'),
                  ],
                ),
              )
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(_error!, textAlign: TextAlign.center),
                    ),
                  )
                : _isPptx
                    ? _buildPptxView(isDark)
                    : _buildDocxView(isDark),
      ),
    );
  }

  Widget _buildDocxView(bool isDark) {
    if (_docxBlocks.isEmpty) {
      return const Center(child: Text('This document has no readable text.'));
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
      itemCount: _docxBlocks.length,
      itemBuilder: (_, idx) {
        final b = _docxBlocks[idx];
        if (b.imageBytes != null) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.memory(b.imageBytes!, fit: BoxFit.contain),
            ),
          );
        }
        if (b.tableRows != null && b.tableRows!.isNotEmpty) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: DataTable(
              border: TableBorder.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                borderRadius: BorderRadius.circular(8),
              ),
              columns: b.tableRows!.first
                  .map((h) => DataColumn(
                        label: Text(
                          h,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ))
                  .toList(),
              rows: b.tableRows!.skip(1).map((row) {
                final colCount = b.tableRows!.first.length;
                final padded = List<String>.generate(
                  colCount,
                  (i) => i < row.length ? row[i] : '',
                );
                return DataRow(
                  cells: padded.map((c) => DataCell(Text(c))).toList(),
                );
              }).toList(),
            ),
          );
        }
        return Padding(
          padding: EdgeInsets.only(bottom: b.isHeading ? 12 : 8, top: b.isHeading ? 8 : 0),
          child: SelectableText(
            b.isBullet ? '•  ${b.text}' : b.text,
            style: TextStyle(
              fontSize: (b.isHeading ? 19.0 : 14.5) * _fontScale,
              fontWeight: b.isHeading
                  ? FontWeight.w800
                  : b.isBold
                      ? FontWeight.w700
                      : FontWeight.w400,
              height: 1.5,
              color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
            ),
          ),
        );
      },
    );
  }

  Widget _buildPptxView(bool isDark) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
      itemCount: _pptxSlides.length,
      separatorBuilder: (_, _) => const SizedBox(height: 16),
      itemBuilder: (_, idx) {
        final slide = _pptxSlides[idx];
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.28 : 0.06),
                blurRadius: 14,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppColors.accentAmber.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'Slide ${slide.slideNumber} / ${_pptxSlides.length}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.accentAmber,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SelectableText(
                slide.title,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
              ),
              if (slide.lines.isNotEmpty) ...[
                const SizedBox(height: 10),
                Divider(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
                const SizedBox(height: 8),
                ...slide.lines.map(
                  (line) => Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('•  ', style: TextStyle(color: AppColors.accentTeal, fontWeight: FontWeight.bold)),
                        Expanded(
                          child: SelectableText(
                            line,
                            style: Theme.of(context).textTheme.bodyMedium?.copyWith(height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (slide.images.isNotEmpty) ...[
                const SizedBox(height: 12),
                ...slide.images.map(
                  (imgBytes) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(imgBytes, fit: BoxFit.contain),
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
