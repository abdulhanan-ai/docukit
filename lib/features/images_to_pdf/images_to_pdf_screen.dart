import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/image_service.dart';
import '../../services/pdf_service.dart';
import '../../services/storage_service.dart';
import '../pdf_viewer/pdf_viewer_screen.dart';

class ImagesToPdfScreen extends StatefulWidget {
  const ImagesToPdfScreen({super.key});

  @override
  State<ImagesToPdfScreen> createState() => _ImagesToPdfScreenState();
}

class _ImagesToPdfScreenState extends State<ImagesToPdfScreen> {
  final ImagePicker _cameraPicker = ImagePicker();
  final List<ScanPageItem> _pages = [];
  final TextEditingController _nameController = TextEditingController();

  ScanFilterMode _globalFilter = ScanFilterMode.original;
  bool _addMargin = true;
  bool _isGenerating = false;
  String _progressText = 'Creating PDF...';

  @override
  void initState() {
    super.initState();
    _nameController.text = 'Scan_${DateFormat('MMM_dd_HHmm').format(DateTime.now())}';
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// Uses FilePicker.pickFiles(type: FileType.image) so Android opens native multi-select
  /// with checkboxes on every phone brand (long-press or tap to select 2, 5, 20+ photos!).
  Future<void> _pickMultipleImages() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.image,
      );
      if (picked.isEmpty) return;
      setState(() {
        for (final f in picked) {
          if (f.path != null) {
            _pages.add(ScanPageItem(file: File(f.path!), filter: _globalFilter));
          }
        }
      });
    } catch (e) {
      _showError('Could not pick images: $e');
    }
  }

  Future<void> _captureFromCamera() async {
    try {
      final shot = await _cameraPicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 95,
      );
      if (shot == null) return;
      setState(() {
        _pages.add(ScanPageItem(file: File(shot.path), filter: _globalFilter));
      });
    } catch (e) {
      _showError('Camera unavailable: $e');
    }
  }

  void _applyGlobalFilter(ScanFilterMode mode) {
    HapticFeedback.selectionClick();
    setState(() {
      _globalFilter = mode;
      for (var i = 0; i < _pages.length; i++) {
        _pages[i] = _pages[i].copyWith(filter: mode);
      }
    });
  }

  /// Opens any selected image in full-screen zoomable preview with live filter switcher!
  void _openFullScreenPreview(int index) {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final item = _pages[index];
            return Scaffold(
              backgroundColor: Colors.black,
              appBar: AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: Text('Page ${index + 1} of ${_pages.length}'),
              ),
              body: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: InteractiveViewer(
                        minScale: 0.8,
                        maxScale: 4.5,
                        child: ColorFiltered(
                          colorFilter: _previewColorFilter(item.filter),
                          child: Image.file(item.file, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      color: const Color(0xFF111827),
                      child: Row(
                        children: [
                          _fullScreenFilterBtn(
                            label: 'Original',
                            selected: item.filter == ScanFilterMode.original,
                            onTap: () {
                              setState(() => _pages[index] = item.copyWith(filter: ScanFilterMode.original));
                              setModalState(() {});
                            },
                          ),
                          const SizedBox(width: 8),
                          _fullScreenFilterBtn(
                            label: 'High-Contrast',
                            selected: item.filter == ScanFilterMode.highContrast,
                            onTap: () {
                              setState(() => _pages[index] = item.copyWith(filter: ScanFilterMode.highContrast));
                              setModalState(() {});
                            },
                          ),
                          const SizedBox(width: 8),
                          _fullScreenFilterBtn(
                            label: 'B&W Scan',
                            selected: item.filter == ScanFilterMode.blackAndWhite,
                            onTap: () {
                              setState(() => _pages[index] = item.copyWith(filter: ScanFilterMode.blackAndWhite));
                              setModalState(() {});
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _fullScreenFilterBtn({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? AppColors.accentTeal : const Color(0xFF1F2937),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.black : Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _generatePdf() async {
    if (_pages.isEmpty) return;
    setState(() {
      _isGenerating = true;
      _progressText = 'Preparing ${_pages.length} page(s)...';
    });

    try {
      final pdfBytes = await PdfService.createPdfFromImages(
        pages: _pages,
        addMargin: _addMargin,
        onProgress: (current, total) {
          if (mounted) {
            setState(() => _progressText = 'Processing page $current of $total...');
          }
        },
      );

      final savedFile = await StorageService.saveBytes(
        bytes: pdfBytes,
        baseName: _nameController.text.trim().isEmpty
            ? 'DocuKit_Scan'
            : _nameController.text.trim(),
        extension: '.pdf',
      );

      if (!mounted) return;
      setState(() => _isGenerating = false);
      HapticFeedback.heavyImpact();
      _showSuccessSheet(savedFile, pdfBytes.length);
    } catch (e) {
      if (mounted) {
        setState(() => _isGenerating = false);
        _showError('Failed to create PDF: $e');
      }
    }
  }

  void _showSuccessSheet(File file, int bytes) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.accentEmerald.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check_circle_rounded,
                  color: AppColors.accentEmerald,
                  size: 32,
                ),
              ),
              const SizedBox(height: 14),
              Text('Saved to Downloads/DocuKit', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              Text(
                '${file.uri.pathSegments.last} • ${DocuFile.formatBytes(bytes)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        StorageService.shareFile(file);
                      },
                      icon: const Icon(Icons.share_rounded, size: 18),
                      label: const Text('Share'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.of(context).push(
                          docuRoute(PdfViewerScreen(initialFile: file)),
                        );
                      },
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 18),
                      label: const Text('Open PDF'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Images to PDF'),
        actions: [
          if (_pages.isNotEmpty)
            IconButton(
              tooltip: 'Clear All',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () => setState(() => _pages.clear()),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // Add buttons bar
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: _sourceButton(
                      isDark: isDark,
                      icon: Icons.photo_library_outlined,
                      label: 'Pick Multiple',
                      color: AppColors.vibrantIndigo,
                      onTap: _pickMultipleImages,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _sourceButton(
                      isDark: isDark,
                      icon: Icons.camera_alt_outlined,
                      label: 'Camera Scan',
                      color: AppColors.accentTeal,
                      onTap: _captureFromCamera,
                    ),
                  ),
                ],
              ),
            ),

            // Document Scan Filter Bar
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 2, 18, 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_fix_high_rounded, size: 17, color: AppColors.accentTeal),
                        const SizedBox(width: 7),
                        Text(
                          'Document Scan Filter',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                        const Spacer(),
                        InkWell(
                          onTap: () => setState(() => _addMargin = !_addMargin),
                          borderRadius: BorderRadius.circular(8),
                          child: Row(
                            children: [
                              Icon(
                                _addMargin
                                    ? Icons.check_box_rounded
                                    : Icons.check_box_outline_blank_rounded,
                                size: 18,
                                color: AppColors.accentTeal,
                              ),
                              const SizedBox(width: 4),
                              Text('Margins', style: Theme.of(context).textTheme.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        _filterChip('Original', ScanFilterMode.original, isDark),
                        const SizedBox(width: 8),
                        _filterChip('High-Contrast', ScanFilterMode.highContrast, isDark),
                        const SizedBox(width: 8),
                        _filterChip('B&W Scan', ScanFilterMode.blackAndWhite, isDark),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            // Reorderable Pages List (tap any page for Full-Screen Preview!)
            Expanded(
              child: _pages.isEmpty
                  ? _buildEmptyState(isDark)
                  : ReorderableListView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 16),
                      itemCount: _pages.length,
                      onReorder: (oldIndex, newIndex) {
                        HapticFeedback.selectionClick();
                        setState(() {
                          if (newIndex > oldIndex) newIndex--;
                          final item = _pages.removeAt(oldIndex);
                          _pages.insert(newIndex, item);
                        });
                      },
                      itemBuilder: (context, index) {
                        final item = _pages[index];
                        return GestureDetector(
                          key: ValueKey('${item.file.path}_$index'),
                          onTap: () => _openFullScreenPreview(index),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.drag_indicator_rounded, size: 20),
                                const SizedBox(width: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: ColorFiltered(
                                    colorFilter: _previewColorFilter(item.filter),
                                    child: Image.file(
                                      item.file,
                                      width: 54,
                                      height: 66,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Page ${index + 1}',
                                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                                              fontSize: 15,
                                            ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${_filterLabel(item.filter)} • Tap to preview',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: item.filter == ScanFilterMode.original
                                              ? (isDark
                                                  ? AppColors.darkTextSecondary
                                                  : AppColors.lightTextSecondary)
                                              : AppColors.accentTeal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Remove Page',
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 20,
                                    color: AppColors.accentRose,
                                  ),
                                  onPressed: () => setState(() => _pages.removeAt(index)),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            // Bottom Filename & Create Button
            Container(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                border: Border(
                  top: BorderSide(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: _nameController,
                    decoration: InputDecoration(
                      labelText: 'Output PDF Name',
                      suffixText: '.pdf',
                      isDense: true,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TactilePrimaryButton(
                    label: _pages.isEmpty
                        ? 'Select Images to Continue'
                        : 'Create PDF (${_pages.length} Page${_pages.length > 1 ? 's' : ''})',
                    icon: Icons.picture_as_pdf_rounded,
                    isLoading: _isGenerating,
                    loadingText: _progressText,
                    onPressed: _pages.isEmpty ? null : _generatePdf,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sourceButton({
    required bool isDark,
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return TactileCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, ScanFilterMode mode, bool isDark) {
    final selected = _globalFilter == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => _applyGlobalFilter(mode),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? AppColors.accentTeal.withValues(alpha: 0.2) : AppColors.primaryIndigo)
                : (isDark ? AppColors.darkBg : AppColors.lightSurfaceElevated),
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected
                  ? (isDark ? AppColors.accentTeal : AppColors.primaryIndigo)
                  : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected
                    ? (isDark ? AppColors.accentTeal : Colors.white)
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
            ),
          ),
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
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: AppColors.accentTeal.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.document_scanner_outlined,
                size: 36,
                color: AppColors.accentTeal,
              ),
            ),
            const SizedBox(height: 16),
            Text('Add Multiple Photos or Scan', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              'Tap "Pick Multiple" to select many photos at once (long-press in picker to select multiple), then tap any page to preview full-screen.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  String _filterLabel(ScanFilterMode mode) {
    switch (mode) {
      case ScanFilterMode.original:
        return 'Original';
      case ScanFilterMode.highContrast:
        return 'High-Contrast';
      case ScanFilterMode.blackAndWhite:
        return 'B&W Scan';
    }
  }

  ColorFilter _previewColorFilter(ScanFilterMode mode) {
    if (mode == ScanFilterMode.blackAndWhite) {
      return const ColorFilter.matrix([
        0.33, 0.59, 0.11, 0, 0,
        0.33, 0.59, 0.11, 0, 0,
        0.33, 0.59, 0.11, 0, 0,
        0, 0, 0, 1, 0,
      ]);
    }
    if (mode == ScanFilterMode.highContrast) {
      return const ColorFilter.matrix([
        1.25, 0, 0, 0, -20,
        0, 1.25, 0, 0, -20,
        0, 0, 1.25, 0, -20,
        0, 0, 0, 1, 0,
      ]);
    }
    return const ColorFilter.mode(Colors.transparent, BlendMode.dst);
  }
}
