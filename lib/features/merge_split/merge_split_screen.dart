import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/native_pdf_service.dart';
import '../../services/pdf_service.dart';
import '../../services/storage_service.dart';
import '../pdf_viewer/pdf_viewer_screen.dart';

class MergeSplitScreen extends StatefulWidget {
  const MergeSplitScreen({super.key});

  @override
  State<MergeSplitScreen> createState() => _MergeSplitScreenState();
}

class _MergeSplitScreenState extends State<MergeSplitScreen> {
  int _tabIndex = 0; // 0 = Merge, 1 = Split

  // Merge state
  final List<File> _mergeFiles = [];
  final TextEditingController _mergeNameCtrl = TextEditingController();
  bool _merging = false;

  // Visual Thumbnail PDF Splitter state (native PdfRenderer + LRU cache for 200+ page PDFs!)
  static const int _maxCachedThumbs = 30;
  File? _splitFile;
  int _splitTotalPages = 0;
  final Set<int> _selectedPages = {};
  final Map<int, Uint8List> _thumbCache = {};
  final List<int> _thumbOrder = [];
  final Set<int> _loadingThumbs = {};
  final TextEditingController _splitNameCtrl = TextEditingController();
  bool _splitting = false;

  @override
  void initState() {
    super.initState();
    final stamp = DateFormat('MMM_dd_HHmm').format(DateTime.now());
    _mergeNameCtrl.text = 'Merged_$stamp';
    _splitNameCtrl.text = 'Split_$stamp';
  }

  @override
  void dispose() {
    _mergeNameCtrl.dispose();
    _splitNameCtrl.dispose();
    NativePdfService.closePdf();
    super.dispose();
  }

  Future<void> _pickMergePdfs() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (files.isEmpty) return;
      setState(() {
        for (final f in files) {
          if (f.path != null) _mergeFiles.add(File(f.path!));
        }
      });
    } catch (e) {
      _showMsg('Could not pick PDFs: $e');
    }
  }

  Future<void> _runMerge() async {
    if (_mergeFiles.length < 2) {
      _showMsg('Select at least 2 PDF files to merge.');
      return;
    }
    setState(() => _merging = true);
    try {
      final bytes = await PdfService.mergePdfs(_mergeFiles);
      final saved = await StorageService.saveBytes(
        bytes: bytes,
        baseName: _mergeNameCtrl.text.trim().isEmpty ? 'Merged_PDF' : _mergeNameCtrl.text.trim(),
        extension: '.pdf',
      );
      if (!mounted) return;
      setState(() => _merging = false);
      HapticFeedback.heavyImpact();
      _showDoneSnack(saved, bytes.length);
    } catch (e) {
      if (mounted) {
        setState(() => _merging = false);
        _showMsg('Merge failed (ensure PDFs are not password-locked): $e');
      }
    }
  }

  Future<void> _pickSplitPdf() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (picked == null || picked.path == null) return;
      final file = File(picked.path!);
      final pages = await NativePdfService.getPageCount(file);
      if (!mounted) return;
      setState(() {
        _splitFile = file;
        _splitTotalPages = pages;
        _selectedPages.clear();
        _thumbCache.clear();
        _thumbOrder.clear();
        _loadingThumbs.clear();
        _splitNameCtrl.text = '${p.basenameWithoutExtension(file.path)}_split';
      });
    } catch (e) {
      _showMsg('Could not read PDF (may be locked or invalid): $e');
    }
  }

  Future<void> _ensureThumbnail(int pageIndex) async {
    final file = _splitFile;
    if (file == null ||
        _thumbCache.containsKey(pageIndex) ||
        _loadingThumbs.contains(pageIndex) ||
        pageIndex < 0 ||
        pageIndex >= _splitTotalPages) {
      return;
    }
    _loadingThumbs.add(pageIndex);
    try {
      final thumbBytes = await NativePdfService.renderPage(
        file: file,
        pageIndex: pageIndex,
        targetWidth: 360,
        quality: 75,
      );
      if (mounted && thumbBytes != null) {
        setState(() {
          _thumbCache[pageIndex] = thumbBytes;
          _thumbOrder.remove(pageIndex);
          _thumbOrder.add(pageIndex);
          while (_thumbOrder.length > _maxCachedThumbs) {
            final evict = _thumbOrder.removeAt(0);
            _thumbCache.remove(evict);
          }
        });
      }
    } catch (_) {
      // Ignore single thumbnail error
    } finally {
      _loadingThumbs.remove(pageIndex);
    }
  }

  void _togglePage(int pageNum) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedPages.contains(pageNum)) {
        _selectedPages.remove(pageNum);
      } else {
        _selectedPages.add(pageNum);
      }
    });
  }

  Future<void> _runSplit() async {
    if (_splitFile == null || _selectedPages.isEmpty) {
      _showMsg('Tick at least 1 page to split.');
      return;
    }
    setState(() => _splitting = true);
    try {
      final sorted = _selectedPages.toList()..sort();
      final bytes = await PdfService.splitPdfPages(
        sourceFile: _splitFile!,
        selectedPages: sorted,
      );
      final saved = await StorageService.saveBytes(
        bytes: bytes,
        baseName: _splitNameCtrl.text.trim().isEmpty
            ? 'Split_PDF'
            : _splitNameCtrl.text.trim(),
        extension: '.pdf',
      );
      if (!mounted) return;
      setState(() => _splitting = false);
      HapticFeedback.heavyImpact();
      _showDoneSnack(saved, bytes.length);
    } catch (e) {
      if (mounted) {
        setState(() => _splitting = false);
        _showMsg('Split failed: $e');
      }
    }
  }

  void _showDoneSnack(File saved, int bytes) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Saved to Downloads/DocuKit (${DocuFile.formatBytes(bytes)})'),
        action: SnackBarAction(
          label: 'Open',
          onPressed: () => Navigator.of(context).push(
            docuRoute(PdfViewerScreen(initialFile: saved)),
          ),
        ),
      ),
    );
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: const Text('Merge & Split PDF')),
      body: SafeArea(
        child: Column(
          children: [
            // Segmented Switcher
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
              child: Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    _tabPill('Merge PDFs', Icons.call_merge_rounded, 0, isDark),
                    _tabPill('Split PDF', Icons.call_split_rounded, 1, isDark),
                  ],
                ),
              ),
            ),
            Expanded(
              child: _tabIndex == 0 ? _buildMergeTab(isDark) : _buildSplitTab(isDark),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabPill(String label, IconData icon, int index, bool isDark) {
    final selected = _tabIndex == index;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          setState(() => _tabIndex = index);
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 11),
          decoration: BoxDecoration(
            color: selected
                ? (isDark ? AppColors.vibrantIndigo : AppColors.primaryIndigo)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 18,
                color: selected
                    ? Colors.white
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                  color: selected
                      ? Colors.white
                      : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMergeTab(bool isDark) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TactileCard(
            onTap: _pickMergePdfs,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.accentCyan.withValues(alpha: 0.45)),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.add_circle_outline_rounded, color: AppColors.accentCyan),
                SizedBox(width: 10),
                Text('Add PDF Files to Merge', style: TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _mergeFiles.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Text(
                      'Select 2 or more PDFs. Drag to reorder them before merging into a single file.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                )
              : ReorderableListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  itemCount: _mergeFiles.length,
                  onReorder: (oldIndex, newIndex) {
                    setState(() {
                      if (newIndex > oldIndex) newIndex--;
                      final item = _mergeFiles.removeAt(oldIndex);
                      _mergeFiles.insert(newIndex, item);
                    });
                  },
                  itemBuilder: (_, index) {
                    final file = _mergeFiles[index];
                    return Container(
                      key: ValueKey('${file.path}_$index'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.drag_indicator_rounded, size: 20),
                          const SizedBox(width: 8),
                          const Icon(Icons.picture_as_pdf_rounded, color: AppColors.accentRose),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              p.basename(file.path),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, size: 19),
                            onPressed: () => setState(() => _mergeFiles.removeAt(index)),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            border: Border(
              top: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
            ),
          ),
          child: Column(
            children: [
              TextField(
                controller: _mergeNameCtrl,
                decoration: InputDecoration(
                  labelText: 'Merged File Name',
                  suffixText: '.pdf',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              TactilePrimaryButton(
                label: 'Merge ${_mergeFiles.length} PDFs & Save',
                icon: Icons.call_merge_rounded,
                isLoading: _merging,
                loadingText: 'Merging PDFs...',
                onPressed: _mergeFiles.length < 2 ? null : _runMerge,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Visual Thumbnail PDF Splitter: shows real rendered pages with a tick (✓) in the top-right corner!
  Widget _buildSplitTab(bool isDark) {
    if (_splitFile == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppColors.accentCyan.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Icon(
                  Icons.checklist_rounded,
                  size: 36,
                  color: AppColors.accentCyan,
                ),
              ),
              const SizedBox(height: 16),
              Text('Visual PDF Splitter', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(
                'Open any PDF to see all pages visually. Tick the pages you want and save them into a brand-new PDF.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 22),
              TactilePrimaryButton(
                label: 'Select PDF to Split',
                icon: Icons.folder_open_rounded,
                onPressed: _pickSplitPdf,
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      children: [
        // Top selected file bar + Select All / Clear
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${p.basename(_splitFile!.path)} (${_selectedPages.length}/$_splitTotalPages ticked)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    if (_selectedPages.length == _splitTotalPages) {
                      _selectedPages.clear();
                    } else {
                      _selectedPages
                        ..clear()
                        ..addAll([for (var i = 1; i <= _splitTotalPages; i++) i]);
                    }
                  });
                },
                child: Text(
                  _selectedPages.length == _splitTotalPages ? 'Clear' : 'All',
                  style: const TextStyle(color: AppColors.accentTeal, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Change PDF',
                icon: const Icon(Icons.folder_open_rounded, size: 20),
                onPressed: _pickSplitPdf,
              ),
            ],
          ),
        ),

        // 2-Column Visual Page Thumbnail Grid with Top-Right Tick (✓) Checkbox
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 0.72,
            ),
            itemCount: _splitTotalPages,
            itemBuilder: (_, idx) {
              final pageNum = idx + 1;
              final ticked = _selectedPages.contains(pageNum);
              final thumb = _thumbCache[idx];
              if (thumb == null) {
                _ensureThumbnail(idx);
              }

              return GestureDetector(
                onTap: () => _togglePage(pageNum),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: ticked
                          ? AppColors.accentTeal
                          : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
                      width: ticked ? 3.0 : 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: ticked
                            ? AppColors.accentTeal.withValues(alpha: 0.25)
                            : Colors.black.withValues(alpha: 0.14),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (thumb == null)
                        const Center(child: CircularProgressIndicator(strokeWidth: 2))
                      else
                        Image.memory(
                          thumb,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      // Subtle tint when ticked
                      if (ticked)
                        Container(color: AppColors.accentTeal.withValues(alpha: 0.12)),
                      // Top-Right Corner Tick (✓) Checkbox
                      Positioned(
                        top: 8,
                        right: 8,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: ticked
                                ? AppColors.accentTeal
                                : Colors.black.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                          ),
                          child: Icon(
                            ticked ? Icons.check_rounded : Icons.circle_outlined,
                            size: 16,
                            color: ticked ? Colors.black : Colors.white70,
                          ),
                        ),
                      ),
                      // Bottom Page Number Badge
                      Positioned(
                        left: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Page $pageNum',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        // Bottom Save Bar
        Container(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          decoration: BoxDecoration(
            color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
            border: Border(
              top: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
            ),
          ),
          child: Column(
            children: [
              TextField(
                controller: _splitNameCtrl,
                decoration: InputDecoration(
                  labelText: 'New PDF Name',
                  suffixText: '.pdf',
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 10),
              TactilePrimaryButton(
                label: _selectedPages.isEmpty
                    ? 'Tick Pages Above to Split'
                    : 'Split ${_selectedPages.length} Ticked Page${_selectedPages.length > 1 ? 's' : ''} & Save',
                icon: Icons.call_split_rounded,
                isLoading: _splitting,
                loadingText: 'Creating New PDF...',
                onPressed: _selectedPages.isEmpty ? null : _runSplit,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
