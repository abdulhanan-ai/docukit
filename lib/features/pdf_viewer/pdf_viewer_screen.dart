import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:printing/printing.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/storage_service.dart';

class PdfViewerScreen extends StatefulWidget {
  final File? initialFile;

  const PdfViewerScreen({super.key, this.initialFile});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  File? _pdfFile;
  final List<Uint8List> _renderedPages = [];
  bool _loading = false;
  String? _error;
  int _currentPage = 1;
  final PageController _pageController = PageController();

  @override
  void initState() {
    super.initState();
    if (widget.initialFile != null) {
      _loadPdf(widget.initialFile!);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _pickPdf() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (result == null || result.files.single.path == null) return;
      await _loadPdf(File(result.files.single.path!));
    } catch (e) {
      setState(() => _error = 'Could not pick PDF: $e');
    }
  }

  Future<void> _loadPdf(File file) async {
    setState(() {
      _pdfFile = file;
      _renderedPages.clear();
      _loading = true;
      _error = null;
      _currentPage = 1;
    });

    try {
      final bytes = await file.readAsBytes();
      final List<Uint8List> pages = [];
      await for (final page in Printing.raster(bytes, dpi: 140)) {
        pages.add(await page.toPng());
      }
      if (!mounted) return;
      setState(() {
        _renderedPages.addAll(pages);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Unable to render PDF. It may be password-protected or corrupted.';
      });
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
            tooltip: 'Open Another PDF',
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
            : _loading
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(strokeWidth: 2.5),
                        SizedBox(height: 14),
                        Text('Rendering PDF pages...'),
                      ],
                    ),
                  )
                : _error != null
                    ? _buildErrorState()
                    : Column(
                        children: [
                          Expanded(
                            child: PageView.builder(
                              controller: _pageController,
                              itemCount: _renderedPages.length,
                              onPageChanged: (idx) => setState(() => _currentPage = idx + 1),
                              itemBuilder: (context, index) {
                                return Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      borderRadius: BorderRadius.circular(14),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(alpha: 0.25),
                                          blurRadius: 18,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    clipBehavior: Clip.antiAlias,
                                    child: InteractiveViewer(
                                      minScale: 0.8,
                                      maxScale: 4.0,
                                      child: Image.memory(
                                        _renderedPages[index],
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          // Page Counter & Navigation Bar
                          Container(
                            margin: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.chevron_left_rounded),
                                  onPressed: _currentPage > 1
                                      ? () => _pageController.previousPage(
                                            duration: const Duration(milliseconds: 220),
                                            curve: Curves.easeOut,
                                          )
                                      : null,
                                ),
                                Text(
                                  'Page $_currentPage of ${_renderedPages.length}',
                                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                        fontSize: 14.5,
                                      ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.chevron_right_rounded),
                                  onPressed: _currentPage < _renderedPages.length
                                      ? () => _pageController.nextPage(
                                            duration: const Duration(milliseconds: 220),
                                            curve: Curves.easeOut,
                                          )
                                      : null,
                                ),
                              ],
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
            Text('Open Any PDF Offline', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Pinch to zoom, swipe between pages, and read lecture notes or assignments completely ad-free.',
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
