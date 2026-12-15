import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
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

  // Split state — supports picking ANY custom individual pages (e.g. 1, 3, 5, 8)
  File? _splitFile;
  int _splitTotalPages = 0;
  final Set<int> _selectedPages = {};
  final TextEditingController _customRangeCtrl = TextEditingController();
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
    _customRangeCtrl.dispose();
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
      final pages = await PdfService.getPageCount(file);
      if (!mounted) return;
      setState(() {
        _splitFile = file;
        _splitTotalPages = pages;
        _selectedPages
          ..clear()
          ..add(1); // Start with page 1 selected so user can pick exact pages
        _customRangeCtrl.text = '1';
        _splitNameCtrl.text = '${p.basenameWithoutExtension(file.path)}_selected';
      });
    } catch (e) {
      _showMsg('Could not read PDF (may be locked or invalid): $e');
    }
  }

  void _syncTextFromSelection() {
    final sorted = _selectedPages.toList()..sort();
    _customRangeCtrl.text = sorted.join(', ');
  }

  void _applyCustomRangeText(String input) {
    final parsed = <int>{};
    for (final part in input.split(',')) {
      final trimmed = part.trim();
      if (trimmed.isEmpty) continue;
      if (trimmed.contains('-')) {
        final bounds = trimmed.split('-');
        if (bounds.length == 2) {
          final start = int.tryParse(bounds[0].trim());
          final end = int.tryParse(bounds[1].trim());
          if (start != null && end != null && start <= end) {
            for (var pNum = start; pNum <= end; pNum++) {
              if (pNum >= 1 && pNum <= _splitTotalPages) parsed.add(pNum);
            }
          }
        }
      } else {
        final single = int.tryParse(trimmed);
        if (single != null && single >= 1 && single <= _splitTotalPages) {
          parsed.add(single);
        }
      }
    }
    setState(() {
      _selectedPages
        ..clear()
        ..addAll(parsed);
    });
  }

  void _togglePage(int pageNum) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedPages.contains(pageNum)) {
        _selectedPages.remove(pageNum);
      } else {
        _selectedPages.add(pageNum);
      }
      _syncTextFromSelection();
    });
  }

  Future<void> _runSplit() async {
    if (_splitFile == null || _selectedPages.isEmpty) {
      _showMsg('Select at least 1 page to extract.');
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
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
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

  Widget _buildSplitTab(bool isDark) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TactileCard(
            onTap: _pickSplitPdf,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: AppColors.accentCyan.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.picture_as_pdf_rounded, color: AppColors.accentCyan),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _splitFile == null
                            ? 'Tap to Select Source PDF'
                            : p.basename(_splitFile!.path),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _splitFile == null
                            ? 'Pick exact pages you want in your new PDF'
                            : '$_splitTotalPages pages total • Tap to change',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (_splitFile != null && _splitTotalPages > 0) ...[
            const SizedBox(height: 16),
            // Quick Select Presets + Custom Input
            Row(
              children: [
                Text(
                  'Select Pages (${_selectedPages.length}/$_splitTotalPages)',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                _presetBtn('All', () {
                  setState(() {
                    _selectedPages
                      ..clear()
                      ..addAll([for (var i = 1; i <= _splitTotalPages; i++) i]);
                    _syncTextFromSelection();
                  });
                }),
                _presetBtn('Odd', () {
                  setState(() {
                    _selectedPages
                      ..clear()
                      ..addAll([for (var i = 1; i <= _splitTotalPages; i += 2) i]);
                    _syncTextFromSelection();
                  });
                }),
                _presetBtn('Even', () {
                  setState(() {
                    _selectedPages
                      ..clear()
                      ..addAll([for (var i = 2; i <= _splitTotalPages; i += 2) i]);
                    _syncTextFromSelection();
                  });
                }),
                _presetBtn('Clear', () {
                  setState(() {
                    _selectedPages.clear();
                    _syncTextFromSelection();
                  });
                }),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _customRangeCtrl,
              onChanged: _applyCustomRangeText,
              decoration: InputDecoration(
                labelText: 'Pages (e.g. 1, 3, 5-8)',
                isDense: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 12),
            // Interactive Page Grid (tap any pages you want!)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                ),
              ),
              child: GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 5,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 1.15,
                ),
                itemCount: _splitTotalPages,
                itemBuilder: (_, idx) {
                  final pageNum = idx + 1;
                  final selected = _selectedPages.contains(pageNum);
                  return GestureDetector(
                    onTap: () => _togglePage(pageNum),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: selected
                            ? (isDark ? AppColors.accentTeal : AppColors.primaryIndigo)
                            : (isDark ? AppColors.darkBg : AppColors.lightSurfaceElevated),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? (isDark ? AppColors.accentTeal : AppColors.primaryIndigo)
                              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
                        ),
                      ),
                      child: Center(
                        child: Text(
                          '$pageNum',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13.5,
                            color: selected
                                ? (isDark ? Colors.black : Colors.white)
                                : (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _splitNameCtrl,
              decoration: InputDecoration(
                labelText: 'Output File Name',
                suffixText: '.pdf',
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            const SizedBox(height: 20),
            TactilePrimaryButton(
              label: _selectedPages.isEmpty
                  ? 'Select Pages Above'
                  : 'Create New PDF (${_selectedPages.length} Page${_selectedPages.length > 1 ? 's' : ''})',
              icon: Icons.call_split_rounded,
              isLoading: _splitting,
              loadingText: 'Creating New PDF...',
              onPressed: _selectedPages.isEmpty ? null : _runSplit,
            ),
          ],
        ],
      ),
    );
  }

  Widget _presetBtn(String label, VoidCallback onTap) {
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: AppColors.accentTeal,
          ),
        ),
      ),
    );
  }
}
