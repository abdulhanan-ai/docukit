import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/storage_service.dart';
import '../compressor/image_compressor_screen.dart';
import '../images_to_pdf/images_to_pdf_screen.dart';
import '../merge_split/merge_split_screen.dart';
import '../password_protect/password_protect_screen.dart';
import '../pdf_viewer/pdf_viewer_screen.dart';

class DashboardScreen extends StatefulWidget {
  final ThemeController themeController;

  const DashboardScreen({super.key, required this.themeController});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<DocuFile> _recentFiles = [];
  bool _loadingFiles = true;

  @override
  void initState() {
    super.initState();
    _loadRecentFiles();
  }

  Future<void> _loadRecentFiles() async {
    setState(() => _loadingFiles = true);
    final files = await StorageService.listRecentFiles();
    if (!mounted) return;
    setState(() {
      _recentFiles = files;
      _loadingFiles = false;
    });
  }

  Future<void> _openScreen(Widget page) async {
    await Navigator.of(context).push(docuRoute(page));
    _loadRecentFiles();
  }

  void _openDocFile(DocuFile doc) {
    if (doc.isPdf) {
      _openScreen(PdfViewerScreen(initialFile: doc.file));
    } else {
      _openImagePreview(doc);
    }
  }

  void _openImagePreview(DocuFile doc) {
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(doc.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                icon: const Icon(Icons.share_rounded),
                onPressed: () => StorageService.shareFile(doc.file),
              ),
            ],
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.0,
              child: Image.file(doc.file, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showFileOptions(DocuFile doc) async {
    HapticFeedback.selectionClick();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 16),
              ListTile(
                leading: const Icon(Icons.visibility_rounded),
                title: const Text('Open File'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openDocFile(doc);
                },
              ),
              ListTile(
                leading: const Icon(Icons.share_rounded),
                title: const Text('Share'),
                onTap: () {
                  Navigator.pop(ctx);
                  StorageService.shareFile(doc.file);
                },
              ),
              ListTile(
                leading: const Icon(Icons.drive_file_rename_outline_rounded),
                title: const Text('Rename'),
                onTap: () {
                  Navigator.pop(ctx);
                  _promptRename(doc);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: AppColors.accentRose),
                title: const Text('Delete', style: TextStyle(color: AppColors.accentRose)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await StorageService.deleteFile(doc.file);
                  _loadRecentFiles();
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Deleted ${doc.name}')),
                    );
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _promptRename(DocuFile doc) async {
    final dotIdx = doc.name.lastIndexOf('.');
    final currentBase = dotIdx > 0 ? doc.name.substring(0, dotIdx) : doc.name;
    final ctrl = TextEditingController(text: currentBase);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename File'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            hintText: 'Enter new file name',
            suffixText: doc.extension,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Rename'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty && result != currentBase) {
      final renamed = await StorageService.renameFile(doc.file, result);
      if (renamed != null) {
        _loadRecentFiles();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Name already exists or invalid.')),
        );
      }
    }
  }

  void _showSettingsSheet() {
    HapticFeedback.lightImpact();
    final totalBytes = _recentFiles.fold<int>(0, (sum, f) => sum + f.sizeBytes);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(context).dividerColor,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text('Settings', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              // Dark / Light Mode Toggle
              Container(
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBg : AppColors.lightBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: SwitchListTile(
                  secondary: Icon(
                    isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                    color: isDark ? AppColors.accentTeal : AppColors.primaryIndigo,
                  ),
                  title: const Text('Dark Mode', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(
                    isDark ? 'Sleek dark slate theme' : 'Clean light theme',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  value: isDark,
                  onChanged: (_) {
                    Navigator.pop(ctx);
                    widget.themeController.toggle();
                  },
                ),
              ),
              const SizedBox(height: 12),
              // Clean Storage Info + Clear Recent
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: BoxDecoration(
                  color: isDark ? AppColors.darkBg : AppColors.lightBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.download_done_rounded, color: AppColors.accentTeal),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Saved in Downloads/DocuKit',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_recentFiles.length} recent file(s) • ${DocuFile.formatBytes(totalBytes)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (_recentFiles.isNotEmpty)
                      TextButton(
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await StorageService.clearAllFiles();
                          _loadRecentFiles();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Cleared recent list')),
                            );
                          }
                        },
                        child: const Text(
                          'Clear',
                          style: TextStyle(color: AppColors.accentRose, fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Center(
                child: Text(
                  'DocuKit v1.0 • 100% Offline',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showAllFilesSheet() {
    HapticFeedback.lightImpact();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkBg : AppColors.lightBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.94,
        builder: (_, scrollCtrl) => Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Theme.of(context).dividerColor,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
              child: Row(
                children: [
                  Text(
                    'All Documents (${_recentFiles.length})',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _recentFiles.isEmpty
                  ? Center(
                      child: Text(
                        'No documents saved yet.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: _recentFiles.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _buildRecentTile(_recentFiles[i], closeSheetCtx: ctx),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: isDark
              ? const RadialGradient(
                  center: Alignment(0.85, -0.75),
                  radius: 1.35,
                  colors: [
                    Color(0xFF102A3A),
                    AppColors.darkBg,
                    Color(0xFF070C17),
                  ],
                )
              : null,
        ),
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _loadRecentFiles,
            color: AppColors.accentTeal,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(
                parent: BouncingScrollPhysics(),
              ),
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                  sliver: SliverList(
                    delegate: SliverChildListDelegate([
                      _buildTopBar(isDark),
                      const SizedBox(height: 18),
                      StaggeredFadeSlide(
                        delayMs: 40,
                        child: _buildHeroCard(isDark),
                      ),
                      const SizedBox(height: 14),
                      StaggeredFadeSlide(
                        delayMs: 110,
                        child: _buildBentoGrid(isDark),
                      ),
                      const SizedBox(height: 24),
                      StaggeredFadeSlide(
                        delayMs: 180,
                        child: _buildRecentSection(isDark),
                      ),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(bool isDark) {
    return Row(
      children: [
        // Brand Logo Icon
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(11),
            gradient: const LinearGradient(
              colors: [AppColors.accentTeal, AppColors.vibrantIndigo],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(
                color: AppColors.accentTeal.withValues(alpha: 0.28),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          child: const Icon(Icons.layers_rounded, color: Colors.white, size: 20),
        ),
        const SizedBox(width: 11),
        Text(
          'DocuKit',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
        ),
        const Spacer(),
        // Dark/Light Theme Toggle
        _topIconBtn(
          icon: isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          tooltip: isDark ? 'Light Mode' : 'Dark Mode',
          accent: isDark ? AppColors.accentAmber : AppColors.primaryIndigo,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.themeController.toggle();
          },
        ),
        const SizedBox(width: 6),
        // Settings
        _topIconBtn(
          icon: Icons.settings_outlined,
          tooltip: 'Settings',
          onTap: _showSettingsSheet,
        ),
      ],
    );
  }

  Widget _topIconBtn({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    Color? accent,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: isDark
            ? AppColors.darkSurface.withValues(alpha: 0.7)
            : AppColors.lightSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: isDark
                ? AppColors.darkBorder.withValues(alpha: 0.7)
                : AppColors.lightBorder,
          ),
        ),
        padding: const EdgeInsets.all(8),
        minimumSize: const Size(40, 40),
      ),
      icon: Icon(
        icon,
        size: 20,
        color: accent ??
            (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
      ),
    );
  }

  Widget _buildHeroCard(bool isDark) {
    return TactileCard(
      onTap: () => _openScreen(const ImagesToPdfScreen()),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: isDark
            ? const LinearGradient(
                colors: [Color(0xFF132238), Color(0xFF0E293A), Color(0xFF141D35)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : const LinearGradient(
                colors: [Color(0xFF28306E), Color(0xFF1F4B6E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
        border: Border.all(
          color: isDark
              ? AppColors.accentTeal.withValues(alpha: 0.35)
              : AppColors.primaryIndigo.withValues(alpha: 0.2),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? AppColors.accentTeal : AppColors.primaryIndigo)
                .withValues(alpha: isDark ? 0.14 : 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: CustomPaint(painter: _HeroScannerPainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppColors.accentTeal.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Icon(
                    Icons.document_scanner_outlined,
                    color: AppColors.accentTeal,
                    size: 26,
                  ),
                ),
                const SizedBox(height: 22),
                const Text(
                  'Scan & Convert\nImages to PDF',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    height: 1.18,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Select multiple photos or scan with B&W filter • Tap to Start',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Colors.white.withValues(alpha: 0.78),
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBentoGrid(bool isDark) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _buildToolCard(
                isDark: isDark,
                icon: Icons.compress_rounded,
                accentColor: AppColors.vibrantIndigo,
                title: 'Image Compressor',
                subtitle: 'Reduce size while keeping clarity',
                onTap: () => _openScreen(const ImageCompressorScreen()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildToolCard(
                isDark: isDark,
                icon: Icons.call_merge_rounded,
                accentColor: AppColors.accentCyan,
                title: 'Merge & Split',
                subtitle: 'Combine or separate PDF files',
                onTap: () => _openScreen(const MergeSplitScreen()),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _buildToolCard(
                isDark: isDark,
                icon: Icons.picture_as_pdf_rounded,
                accentColor: AppColors.accentTeal,
                title: 'PDF Viewer',
                subtitle: 'Fast vertical PDF reader & zoom',
                onTap: () => _openScreen(const PdfViewerScreen()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildToolCard(
                isDark: isDark,
                icon: Icons.lock_outline_rounded,
                accentColor: AppColors.accentEmerald,
                title: 'Lock PDF',
                subtitle: 'Want to lock a PDF? Set a password',
                onTap: () => _openScreen(const PasswordProtectScreen()),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildToolCard({
    required bool isDark,
    required IconData icon,
    required Color accentColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return TactileCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: isDark
            ? LinearGradient(
                colors: [
                  AppColors.darkSurfaceElevated.withValues(alpha: 0.88),
                  AppColors.darkSurface.withValues(alpha: 0.95),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isDark ? null : AppColors.lightSurface,
        border: Border.all(
          color: isDark
              ? AppColors.darkBorder.withValues(alpha: 0.85)
              : AppColors.lightBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.25)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isDark ? 0.16 : 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.35),
              ),
            ),
            child: Icon(icon, color: accentColor, size: 21),
          ),
          const SizedBox(height: 13),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
              maxLines: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11.6,
                ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildRecentSection(bool isDark) {
    final previewItems = _recentFiles.take(5).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              'Recent Documents',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                  ),
            ),
            const Spacer(),
            if (_recentFiles.isNotEmpty)
              TextButton(
                onPressed: _showAllFilesSheet,
                child: Text(
                  'See All',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.accentCyan : AppColors.primaryIndigo,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (_loadingFiles)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
          )
        else if (previewItems.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 20),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkSurface.withValues(alpha: 0.7)
                  : AppColors.lightSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.folder_open_rounded,
                  size: 36,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
                const SizedBox(height: 10),
                Text(
                  'No documents yet',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  'Files you create or compress are saved straight to Downloads/DocuKit and appear here.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: previewItems.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) => _buildRecentTile(previewItems[i]),
          ),
      ],
    );
  }

  Widget _buildRecentTile(DocuFile doc, {BuildContext? closeSheetCtx}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return TactileCard(
      onTap: () {
        if (closeSheetCtx != null) Navigator.pop(closeSheetCtx);
        _openDocFile(doc);
      },
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.darkSurface.withValues(alpha: 0.85)
            : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? AppColors.darkBorder.withValues(alpha: 0.7)
              : AppColors.lightBorder,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 46,
            decoration: BoxDecoration(
              color: doc.isPdf
                  ? AppColors.accentRose.withValues(alpha: isDark ? 0.16 : 0.1)
                  : AppColors.accentCyan.withValues(alpha: isDark ? 0.16 : 0.1),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: (doc.isPdf ? AppColors.accentRose : AppColors.accentCyan)
                    .withValues(alpha: 0.35),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: doc.isPdf
                ? const Center(
                    child: Icon(
                      Icons.picture_as_pdf_rounded,
                      color: AppColors.accentRose,
                      size: 22,
                    ),
                  )
                : Image.file(
                    File(doc.file.path),
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                      Icons.image_rounded,
                      color: AppColors.accentCyan,
                      size: 22,
                    ),
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  doc.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${doc.formattedSize} • ${doc.formattedDate}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11.8,
                      ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Share',
            icon: Icon(
              Icons.share_outlined,
              size: 19,
              color: isDark
                  ? AppColors.darkTextSecondary
                  : AppColors.lightTextSecondary,
            ),
            onPressed: () {
              HapticFeedback.lightImpact();
              StorageService.shareFile(doc.file);
            },
          ),
          IconButton(
            tooltip: 'More Options',
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 20,
              color: isDark
                  ? AppColors.darkTextSecondary
                  : AppColors.lightTextSecondary,
            ),
            onPressed: () {
              if (closeSheetCtx != null) Navigator.pop(closeSheetCtx);
              _showFileOptions(doc);
            },
          ),
        ],
      ),
    );
  }
}

class _HeroScannerPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = AppColors.accentTeal.withValues(alpha: 0.06)
      ..strokeWidth = 1;

    const step = 22.0;
    for (double x = size.width * 0.42; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(size.width * 0.42, y), Offset(size.width, y), gridPaint);
    }

    final glowPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          AppColors.accentTeal.withValues(alpha: 0.28),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: Offset(size.width * 0.78, size.height * 0.36),
          radius: 78,
        ),
      );
    canvas.drawCircle(Offset(size.width * 0.78, size.height * 0.36), 78, glowPaint);

    canvas.save();
    canvas.translate(size.width * 0.76, size.height * 0.35);
    canvas.rotate(-0.22);

    final docRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-38, -28, 76, 56),
      const Radius.circular(10),
    );
    canvas.drawRRect(
      docRect,
      Paint()..color = Colors.white.withValues(alpha: 0.12),
    );
    canvas.drawRRect(
      docRect,
      Paint()
        ..color = AppColors.accentTeal.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-24, -12), const Offset(16, -12), linePaint);
    canvas.drawLine(const Offset(-24, -2), const Offset(22, -2), linePaint);
    canvas.drawLine(const Offset(-24, 8), const Offset(8, 8), linePaint);

    final beamPaint = Paint()
      ..color = AppColors.accentTeal
      ..strokeWidth = 2.6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawLine(const Offset(-44, 0), const Offset(44, 0), beamPaint);
    canvas.drawLine(
      const Offset(-44, 0),
      const Offset(44, 0),
      Paint()
        ..color = Colors.white
        ..strokeWidth = 1.2,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
