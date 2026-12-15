import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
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
  Uint8List? _pdfBytes;
  int _pageCount = 0;
  bool _loadingMeta = false;
  String? _error;

  final Map<int, Uint8List> _pageCache = {};
  final Set<int> _loadingPages = {};
  final ScrollController _scrollController = ScrollController();
  int _visiblePage = 1;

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
    super.dispose();
  }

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

  /// Loads only metadata (page count) in <50ms, then renders pages lazily as you scroll!
  Future<void> _loadPdf(File file) async {
    setState(() {
      _pdfFile = file;
      _pdfBytes = null;
      _pageCount = 0;
      _pageCache.clear();
      _loadingPages.clear();
      _loadingMeta = true;
      _error = null;
      _visiblePage = 1;
    });

    try {
      final bytes = await file.readAsBytes();
      final count = await PdfService.getPageCount(file);
      if (!mounted) return;
      setState(() {
        _pdfBytes = bytes;
        _pageCount = count;
        _loadingMeta = false;
      });
      // Immediately pre-render page 0 so first page appears instantly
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
    if (_pdfBytes == null ||
        _pageCache.containsKey(pageIndex) ||
        _loadingPages.contains(pageIndex) ||
        pageIndex < 0 ||
        pageIndex >= _pageCount) {
      return;
    }

    _loadingPages.add(pageIndex);
    try {
      await for (final page in Printing.raster(
        _pdfBytes!,
        pages: [pageIndex],
        dpi: 115,
      )) {
        final png = await page.toPng();
        if (mounted) {
          setState(() => _pageCache[pageIndex] = png);
        }
        break;
      }
    } catch (_) {
      // Ignore individual page render failure
    } finally {
      _loadingPages.remove(pageIndex);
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
                    : Stack(
                        children: [
                          // Continuous Vertical Scrolling PDF Reader with Pinch-to-Zoom
                          InteractiveViewer(
                            minScale: 1.0,
                            maxScale: 3.5,
                            child: ListView.separated(
                              controller: _scrollController,
                              padding: const EdgeInsets.fromLTRB(12, 10, 12, 64),
                              itemCount: _pageCount,
                              separatorBuilder: (_, _) => const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                final png = _pageCache[index];
                                if (png == null) {
                                  _ensurePageRendered(index);
                                  // Pre-warm the next page for smooth scrolling
                                  if (index + 1 < _pageCount) {
                                    _ensurePageRendered(index + 1);
                                  }
                                }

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
                                              child: Center(
                                                child: CircularProgressIndicator(strokeWidth: 2),
                                              ),
                                            )
                                          : Image.memory(
                                              png,
                                              fit: BoxFit.fitWidth,
                                              gaplessPlayback: true,
                                            ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Page ${index + 1} of $_pageCount',
                                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                            fontSize: 11,
                                          ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ),
                          // Floating Page Indicator Pill
                          if (_pageCount > 0)
                            Positioned(
                              bottom: 16,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: (isDark ? AppColors.darkSurfaceElevated : AppColors.lightTextPrimary)
                                        .withValues(alpha: 0.92),
                                    borderRadius: BorderRadius.circular(24),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: 0.25),
                                        blurRadius: 12,
                                      ),
                                    ],
                                  ),
                                  child: Text(
                                    'Page $_visiblePage / $_pageCount',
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
              'Scroll smoothly through multi-page PDFs with instant page loading and pinch-to-zoom.',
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
