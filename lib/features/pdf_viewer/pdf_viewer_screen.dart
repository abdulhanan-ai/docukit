import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/native_pdf_service.dart';
import '../../services/pdf_service.dart';
import '../../services/storage_service.dart';

class PdfViewerScreen extends StatefulWidget {
  final File? initialFile;

  const PdfViewerScreen({super.key, this.initialFile});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  File? _pdfFile;
  int _pageCount = 0;
  bool _loadingMeta = false;
  String? _error;

  // LRU Page Cache (max 14 pages in RAM so 500-page PDFs stay ultra-fast & low memory!)
  static const int _maxCachedPages = 14;
  final Map<int, Uint8List> _pageCache = {};
  final List<int> _cacheOrder = [];
  final Set<int> _loadingPages = {};
  final ScrollController _scrollController = ScrollController();
  int _visiblePage = 1;

  // PDF Markup / Highlight Editing State (per-page normalized 0..1 strokes)
  bool _markupMode = false;
  bool _savingMarkup = false;
  Color _activeColor = const Color(0xFFFACC15); // Yellow highlighter
  bool _isHighlighter = true;
  final Map<int, List<PdfMarkupStroke>> _pageStrokes = {};
  final List<int> _undoPageOrder = [];

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateVisiblePage);
    if (widget.initialFile != null) {
      _loadPdf(widget.initialFile!);
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateVisiblePage);
    _scrollController.dispose();
    NativePdfService.closePdf();
    super.dispose();
  }

  bool get _hasAnyStrokes => _pageStrokes.values.any((list) => list.isNotEmpty);

  void _updateVisiblePage() {
    if (_pageCount <= 1 || !_scrollController.hasClients) return;
    final maxScroll = _scrollController.position.maxScrollExtent;
    if (maxScroll <= 0) return;
    final ratio = (_scrollController.offset / maxScroll).clamp(0.0, 1.0);
    final page = (ratio * (_pageCount - 1)).round() + 1;
    if (page != _visiblePage) {
      setState(() => _visiblePage = page);
    }
  }

  Future<void> _pickPdf() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (picked == null || picked.path == null) return;
      await _loadPdf(File(picked.path!));
    } catch (e) {
      setState(() => _error = 'Could not pick PDF: $e');
    }
  }

  Future<void> _loadPdf(File file) async {
    setState(() {
      _pdfFile = file;
      _pageCount = 0;
      _pageCache.clear();
      _cacheOrder.clear();
      _loadingPages.clear();
      _pageStrokes.clear();
      _undoPageOrder.clear();
      _markupMode = false;
      _loadingMeta = true;
      _error = null;
      _visiblePage = 1;
    });

    try {
      final count = await NativePdfService.getPageCount(file);
      if (!mounted) return;
      if (count <= 0) {
        setState(() {
          _loadingMeta = false;
          _error = 'This PDF has no readable pages.';
        });
        return;
      }
      setState(() {
        _pageCount = count;
        _loadingMeta = false;
      });
      _ensurePageRendered(0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMeta = false;
        _error = 'Unable to open PDF. It may be password-protected or corrupted.';
      });
    }
  }

  Future<void> _ensurePageRendered(int pageIndex) async {
    final file = _pdfFile;
    if (file == null ||
        _pageCache.containsKey(pageIndex) ||
        _loadingPages.contains(pageIndex) ||
        pageIndex < 0 ||
        pageIndex >= _pageCount) {
      return;
    }

    _loadingPages.add(pageIndex);
    try {
      final jpgBytes = await NativePdfService.renderPage(
        file: file,
        pageIndex: pageIndex,
        targetWidth: 1120,
        quality: 86,
      );
      if (mounted && jpgBytes != null) {
        setState(() {
          _pageCache[pageIndex] = jpgBytes;
          _cacheOrder.remove(pageIndex);
          _cacheOrder.add(pageIndex);
          while (_cacheOrder.length > _maxCachedPages) {
            final evict = _cacheOrder.removeAt(0);
            _pageCache.remove(evict);
          }
        });
      }
    } catch (_) {
      // Ignore single page failure
    } finally {
      _loadingPages.remove(pageIndex);
    }
  }

  void _undoLastStroke() {
    if (_undoPageOrder.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      final pageIdx = _undoPageOrder.removeLast();
      final list = _pageStrokes[pageIdx];
      if (list != null && list.isNotEmpty) {
        list.removeLast();
      }
    });
  }

  Future<void> _saveAnnotatedPdf() async {
    if (_pdfFile == null || !_hasAnyStrokes) return;
    setState(() => _savingMarkup = true);
    try {
      final outBytes = await PdfService.saveAnnotatedPdf(
        sourceFile: _pdfFile!,
        pageStrokes: _pageStrokes,
      );
      final base = p.basenameWithoutExtension(_pdfFile!.path);
      final saved = await StorageService.saveBytes(
        bytes: outBytes,
        baseName: '${base}_marked',
        extension: '.pdf',
      );
      if (!mounted) return;
      setState(() {
        _savingMarkup = false;
        _markupMode = false;
      });
      HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Marked PDF saved to Downloads/DocuKit (${p.basename(saved.path)})'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => StorageService.shareFile(saved),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _savingMarkup = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save marked PDF: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = _pdfFile != null ? p.basename(_pdfFile!.path) : 'PDF Viewer';

    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (_pdfFile != null && !_loadingMeta && _error == null)
            IconButton(
              tooltip: _markupMode ? 'Done Marking' : 'Highlight / Mark PDF',
              icon: Icon(
                _markupMode ? Icons.check_circle_rounded : Icons.edit_note_rounded,
                color: _markupMode ? AppColors.accentTeal : null,
              ),
              onPressed: () {
                HapticFeedback.selectionClick();
                setState(() => _markupMode = !_markupMode);
              },
            ),
          IconButton(
            tooltip: 'Open PDF',
            icon: const Icon(Icons.folder_open_rounded),
            onPressed: _pickPdf,
          ),
          if (_pdfFile != null)
            IconButton(
              tooltip: 'Share PDF',
              icon: const Icon(Icons.share_rounded),
              onPressed: () => StorageService.shareFile(_pdfFile!),
            ),
        ],
      ),
      body: SafeArea(
        child: _pdfFile == null
            ? _buildEmptyState(isDark)
            : _loadingMeta
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(strokeWidth: 2.4),
                        SizedBox(height: 12),
                        Text('Opening PDF...'),
                      ],
                    ),
                  )
                : _error != null
                    ? _buildErrorState()
                    : Column(
                        children: [
                          if (_markupMode) _buildMarkupToolbar(isDark),
                          Expanded(
                            child: Stack(
                              children: [
                                InteractiveViewer(
                                  panEnabled: !_markupMode,
                                  scaleEnabled: !_markupMode,
                                  minScale: 1.0,
                                  maxScale: 3.5,
                                  child: ListView.separated(
                                    controller: _scrollController,
                                    physics: _markupMode
                                        ? const NeverScrollableScrollPhysics()
                                        : const BouncingScrollPhysics(),
                                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 72),
                                    itemCount: _pageCount,
                                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                                    itemBuilder: (context, index) {
                                      final png = _pageCache[index];
                                      if (png == null) {
                                        _ensurePageRendered(index);
                                        if (index + 1 < _pageCount) {
                                          _ensurePageRendered(index + 1);
                                        }
                                      }
                                      return _buildPageCard(index, png);
                                    },
                                  ),
                                ),
                                if (_pageCount > 0)
                                  Positioned(
                                    bottom: 16,
                                    left: 0,
                                    right: 0,
                                    child: Center(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 16, vertical: 8),
                                        decoration: BoxDecoration(
                                          color: (isDark
                                                  ? AppColors.darkSurfaceElevated
                                                  : AppColors.lightTextPrimary)
                                              .withValues(alpha: 0.92),
                                          borderRadius: BorderRadius.circular(24),
                                        ),
                                        child: Text(
                                          _markupMode
                                              ? 'Marking Page $_visiblePage / $_pageCount'
                                              : 'Page $_visiblePage / $_pageCount',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
      ),
    );
  }

  Widget _buildMarkupToolbar(bool isDark) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        border: Border(
          bottom: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
        ),
      ),
      child: Row(
        children: [
          _toolDot(const Color(0xFFFACC15), true),  // Yellow Highlighter
          const SizedBox(width: 7),
          _toolDot(const Color(0xFF4ADE80), true),  // Green Highlighter
          const SizedBox(width: 7),
          _toolDot(const Color(0xFFF472B6), true),  // Pink Highlighter
          const SizedBox(width: 7),
          _toolDot(const Color(0xFFE11D48), false), // Red Pen
          const SizedBox(width: 7),
          _toolDot(const Color(0xFF2563EB), false), // Blue Pen
          const Spacer(),
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo_rounded, size: 20),
            onPressed: _undoPageOrder.isEmpty ? null : _undoLastStroke,
          ),
          FilledButton.icon(
            onPressed: (_hasAnyStrokes && !_savingMarkup) ? _saveAnnotatedPdf : null,
            icon: _savingMarkup
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.save_rounded, size: 16),
            label: const Text('Save', style: TextStyle(fontSize: 12.5)),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolDot(Color color, bool highlighter) {
    final selected = _activeColor == color && _isHighlighter == highlighter;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _activeColor = color;
          _isHighlighter = highlighter;
        });
      },
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? AppColors.accentTeal : Colors.white,
            width: selected ? 3 : 1.4,
          ),
        ),
        child: Icon(
          highlighter ? Icons.highlight_rounded : Icons.edit_rounded,
          size: 13,
          color: highlighter ? Colors.black87 : Colors.white,
        ),
      ),
    );
  }

  Widget _buildPageCard(int index, Uint8List? png) {
    final strokes = _pageStrokes[index] ?? const <PdfMarkupStroke>[];

    return Column(
      children: [
        Container(
          width: double.infinity,
          constraints: const BoxConstraints(minHeight: 420),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(10),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.18),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: png == null
              ? const SizedBox(
                  height: 460,
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                )
              : LayoutBuilder(
                  builder: (ctx, constraints) {
                    return Stack(
                      children: [
                        Image.memory(
                          png,
                          width: constraints.maxWidth,
                          fit: BoxFit.fitWidth,
                          gaplessPlayback: true,
                        ),
                        Positioned.fill(
                          child: LayoutBuilder(
                            builder: (_, box) {
                              final w = box.maxWidth;
                              final h = box.maxHeight;
                              return GestureDetector(
                                behavior: _markupMode
                                    ? HitTestBehavior.opaque
                                    : HitTestBehavior.translucent,
                                onPanStart: _markupMode && w > 0 && h > 0
                                    ? (d) {
                                        final nx = (d.localPosition.dx / w).clamp(0.0, 1.0);
                                        final ny = (d.localPosition.dy / h).clamp(0.0, 1.0);
                                        final stroke = PdfMarkupStroke(
                                          normalizedPoints: [Offset(nx, ny)],
                                          r: (_activeColor.r * 255).round(),
                                          g: (_activeColor.g * 255).round(),
                                          b: (_activeColor.b * 255).round(),
                                          opacity: _isHighlighter ? 0.38 : 0.95,
                                          pdfStrokeWidth: _isHighlighter ? 14.0 : 2.5,
                                        );
                                        setState(() {
                                          _pageStrokes.putIfAbsent(index, () => []).add(stroke);
                                          _undoPageOrder.add(index);
                                        });
                                      }
                                    : null,
                                onPanUpdate: _markupMode && w > 0 && h > 0
                                    ? (d) {
                                        final list = _pageStrokes[index];
                                        if (list == null || list.isEmpty) return;
                                        final nx = (d.localPosition.dx / w).clamp(0.0, 1.0);
                                        final ny = (d.localPosition.dy / h).clamp(0.0, 1.0);
                                        setState(() {
                                          list.last.normalizedPoints.add(Offset(nx, ny));
                                        });
                                      }
                                    : null,
                                child: CustomPaint(
                                  painter: _PdfPageMarkupPainter(strokes),
                                  size: Size(w, h),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
        ),
        const SizedBox(height: 4),
        Text(
          'Page ${index + 1} of $_pageCount',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildEmptyState(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                color: AppColors.accentTeal.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Icon(
                Icons.picture_as_pdf_rounded,
                size: 38,
                color: AppColors.accentTeal,
              ),
            ),
            const SizedBox(height: 18),
            Text('Fast Vertical PDF Viewer', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Scroll smoothly through multi-page PDFs, pinch to zoom, and highlight or mark notes directly on any page.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
            TactilePrimaryButton(
              label: 'Pick PDF File',
              icon: Icons.folder_open_rounded,
              onPressed: _pickPdf,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline_rounded, size: 48, color: AppColors.accentRose),
            const SizedBox(height: 12),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            TactilePrimaryButton(
              label: 'Choose Another PDF',
              icon: Icons.folder_open_rounded,
              onPressed: _pickPdf,
            ),
          ],
        ),
      ),
    );
  }
}

class _PdfPageMarkupPainter extends CustomPainter {
  final List<PdfMarkupStroke> strokes;

  _PdfPageMarkupPainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      if (s.normalizedPoints.length < 2) continue;
      final paint = Paint()
        ..color = Color.fromRGBO(s.r, s.g, s.b, s.opacity)
        ..strokeWidth = s.pdfStrokeWidth > 5 ? 16.0 : 3.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final path = Path()
        ..moveTo(
          s.normalizedPoints.first.dx * size.width,
          s.normalizedPoints.first.dy * size.height,
        );
      for (var i = 1; i < s.normalizedPoints.length; i++) {
        path.lineTo(
          s.normalizedPoints[i].dx * size.width,
          s.normalizedPoints[i].dy * size.height,
        );
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PdfPageMarkupPainter oldDelegate) => true;
}
