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
  bool _showSearch = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRecentFiles();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadRecentFiles() async {
    setState(() => _loadingFiles = true);
    final files = await StorageService.listRecentFiles(
      query: _searchController.text.trim(),
    );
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
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(16),
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).cardColor,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: Theme.of(context).dividerColor),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      doc.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.share_rounded, size: 20),
                    onPressed: () => StorageService.shareFile(doc.file),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.55,
                  ),
                  child: InteractiveViewer(
                    child: Image.file(doc.file, fit: BoxFit.contain),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${doc.formattedSize} • ${doc.formattedDate}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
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

  void _showSettingsSheet() async {
    HapticFeedback.lightImpact();
    final dir = await StorageService.getOutputDirectory();
    final totalBytes = _recentFiles.fold<int>(0, (sum, f) => sum + f.sizeBytes);
    if (!mounted) return;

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
              Row(
                children: [
                  const Icon(Icons.verified_user_rounded, color: AppColors.accentTeal),
                  const SizedBox(width: 10),
                  Text('DocuKit Privacy & Storage', style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
              const SizedBox(height: 14),
              _infoRow('Mode', '100% Offline • Zero Internet Permission'),
              _infoRow('Ads & Trackers', 'None (0% Ads)'),
              _infoRow('File Processing', 'Non-Destructive (Originals Always Safe)'),
              _infoRow('Saved Files', '${_recentFiles.length} files (${DocuFile.formatBytes(totalBytes)})'),
              _infoRow('Output Folder', dir.path),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    widget.themeController.toggle();
                  },
                  icon: Icon(isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded),
                  label: Text(isDark ? 'Switch to Clean Light Mode' : 'Switch to Dark Slate Mode'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 115,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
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
                        'No documents in DocuKit_Output yet.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: _recentFiles.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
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
                      if (_showSearch) ...[
                        const SizedBox(height: 12),
                        _buildSearchField(isDark),
                      ],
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
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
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
          child: const Icon(Icons.layers_rounded, color: Colors.white, size: 19),
        ),
        const SizedBox(width: 10),
        Text(
          'DocuKit',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 21,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
        ),
        const SizedBox(width: 10),
        // • Offline Pill Badge
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isDark
                ? AppColors.darkSurfaceElevated.withValues(alpha: 0.9)
                : AppColors.lightSurfaceElevated,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: const BoxDecoration(
                  color: AppColors.accentTeal,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'Offline',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.darkTextSecondary
                      : AppColors.lightTextSecondary,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        _topIconBtn(
          icon: _showSearch ? Icons.close_rounded : Icons.search_rounded,
          tooltip: 'Search Documents',
          onTap: () {
            setState(() {
              _showSearch = !_showSearch;
              if (!_showSearch) {
                _searchController.clear();
                _loadRecentFiles();
              }
            });
          },
        ),
        const SizedBox(width: 4),
        // Dark/Light Theme Toggle Icon (replaces notification bell)
        _topIconBtn(
          icon: isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
          tooltip: isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
          accent: isDark ? AppColors.accentAmber : AppColors.primaryIndigo,
          onTap: () {
            HapticFeedback.lightImpact();
            widget.themeController.toggle();
          },
        ),
        const SizedBox(width: 4),
        _topIconBtn(
          icon: Icons.settings_outlined,
          tooltip: 'Privacy & Storage',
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
        minimumSize: const Size(38, 38),
      ),
      icon: Icon(
        icon,
        size: 19,
        color: accent ??
            (isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary),
      ),
    );
  }

  Widget _buildSearchField(bool isDark) {
    return TextField(
      controller: _searchController,
      autofocus: true,
      onChanged: (_) => _loadRecentFiles(),
      decoration: InputDecoration(
        hintText: 'Search DocuKit_Output files...',
        prefixIcon: const Icon(Icons.search_rounded, size: 20),
        filled: true,
        fillColor: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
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
          // Subtle scanner grid & glowing beam artwork on the right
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
                  'Scan photos, notes & receipts with B&W filter • Tap to Start',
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
                subtitle: '4.2 MB → 650 KB • Save up to 85%',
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
                subtitle: 'Read & zoom PDF documents',
                onTap: () => _openScreen(const PdfViewerScreen()),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildToolCard(
                isDark: isDark,
                icon: Icons.lock_outline_rounded,
                accentColor: AppColors.accentEmerald,
                title: 'Password Protect',
                subtitle: 'AES-256 encrypt & lock PDFs',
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
      padding: const EdgeInsets.all(16),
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
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: isDark ? 0.16 : 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: accentColor.withValues(alpha: 0.35),
              ),
            ),
            child: Icon(icon, color: accentColor, size: 22),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontSize: 11.8,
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
                  'Scan images to PDF or compress a photo — files saved in DocuKit_Output appear here automatically.',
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
            separatorBuilder: (_, __) => const SizedBox(height: 10),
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
          // Thumbnail Badge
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
                    errorBuilder: (_, __, ___) => const Icon(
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
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 12,
                      ),
                ),
              ],
            ),
          ),
          // 1-tap Share Button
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

/// Draws the subtle tech grid + isometric floating page + teal scan beam on the Hero Card.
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

    // Soft teal ambient glow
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

    // Stylized slanted document sheet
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

    // Document lines
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.3)
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(-24, -12), const Offset(16, -12), linePaint);
    canvas.drawLine(const Offset(-24, -2), const Offset(22, -2), linePaint);
    canvas.drawLine(const Offset(-24, 8), const Offset(8, 8), linePaint);

    // Glowing teal laser scan bar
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
