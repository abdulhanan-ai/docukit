import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/image_service.dart';
import '../../services/storage_service.dart';

class ImageCompressorScreen extends StatefulWidget {
  const ImageCompressorScreen({super.key});

  @override
  State<ImageCompressorScreen> createState() => _ImageCompressorScreenState();
}

class _ImageCompressorScreenState extends State<ImageCompressorScreen> {
  final ImagePicker _picker = ImagePicker();

  File? _selectedFile;
  Uint8List? _sourceBytes;
  Uint8List? _compressedPreviewBytes;
  ImageInfoResult? _imageInfo;

  double _quality = 75;
  ResolutionPreset _resolution = ResolutionPreset.original;
  OutputFormat _format = OutputFormat.jpeg;
  bool _estimating = false;
  bool _saving = false;
  Timer? _debounce;

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _pickImage() async {
    try {
      final picked = await _picker.pickImage(source: ImageSource.gallery);
      if (picked == null) return;
      final file = File(picked.path);
      final bytes = await file.readAsBytes();
      final info = await ImageService.inspectImage(file);

      if (!mounted) return;
      setState(() {
        _selectedFile = file;
        _sourceBytes = bytes;
        _imageInfo = info;
        _compressedPreviewBytes = null;
      });
      _runLiveCompressionEstimate();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open image: $e')),
        );
      }
    }
  }

  void _scheduleEstimate() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 220), _runLiveCompressionEstimate);
  }

  Future<void> _runLiveCompressionEstimate() async {
    final source = _sourceBytes;
    if (source == null) return;
    setState(() => _estimating = true);

    try {
      final compressed = await ImageService.compressImage(
        sourceBytes: source,
        quality: _quality.round(),
        resolution: _resolution,
        format: _format,
      );
      if (!mounted) return;
      setState(() {
        _compressedPreviewBytes = compressed;
        _estimating = false;
      });
    } catch (_) {
      if (mounted) setState(() => _estimating = false);
    }
  }

  Future<void> _compressAndSave() async {
    if (_selectedFile == null || _sourceBytes == null) return;
    setState(() => _saving = true);

    try {
      final outputBytes = _compressedPreviewBytes ??
          await ImageService.compressImage(
            sourceBytes: _sourceBytes!,
            quality: _quality.round(),
            resolution: _resolution,
            format: _format,
          );

      final origBase = p.basenameWithoutExtension(_selectedFile!.path);
      final ext = _format == OutputFormat.pdf ? '.pdf' : '.jpg';
      final saved = await StorageService.saveBytes(
        bytes: outputBytes,
        baseName: '${origBase}_compressed',
        extension: ext,
      );

      if (!mounted) return;
      setState(() => _saving = false);
      HapticFeedback.heavyImpact();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved ${p.basename(saved.path)} (${DocuFile.formatBytes(outputBytes.length)})'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => StorageService.shareFile(saved),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Compression failed: $e')),
        );
      }
    }
  }

  void _cycleResolution() {
    HapticFeedback.selectionClick();
    setState(() {
      if (_resolution == ResolutionPreset.original) {
        _resolution = ResolutionPreset.hd1920;
      } else if (_resolution == ResolutionPreset.hd1920) {
        _resolution = ResolutionPreset.medium1280;
      } else {
        _resolution = ResolutionPreset.original;
      }
    });
    _scheduleEstimate();
  }

  void _toggleFormat() {
    HapticFeedback.selectionClick();
    setState(() {
      _format = _format == OutputFormat.jpeg ? OutputFormat.pdf : OutputFormat.jpeg;
    });
    _scheduleEstimate();
  }

  String get _resolutionLabel {
    switch (_resolution) {
      case ResolutionPreset.original:
        return 'Resolution: Original';
      case ResolutionPreset.hd1920:
        return 'Resolution: HD (1920px)';
      case ResolutionPreset.medium1280:
        return 'Resolution: Compact (1280px)';
    }
  }

  String get _qualityDescription {
    if (_quality <= 35) return 'Maximum size reduction for fast uploads';
    if (_quality <= 80) return 'Optimized resolution with crisp text legibility';
    return 'Near-lossless quality with lighter compression';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final beforeBytes = _imageInfo?.sizeBytes ?? 0;
    final afterBytes = _compressedPreviewBytes?.length ?? beforeBytes;
    final savedBytes = (beforeBytes - afterBytes).clamp(0, beforeBytes);
    final savedPercent = beforeBytes > 0 ? ((savedBytes / beforeBytes) * 100).round() : 0;
    final afterRatio = beforeBytes > 0 ? (afterBytes / beforeBytes).clamp(0.06, 1.0) : 0.0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Image Compressor'),
        actions: [
          if (_selectedFile != null)
            IconButton(
              tooltip: 'Change Image',
              icon: const Icon(Icons.photo_library_outlined),
              onPressed: _pickImage,
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Image Preview Card (matching right reference mockup)
              _buildPreviewCard(isDark),
              const SizedBox(height: 16),

              // 2. Visual Before / After Compression Bars Card
              _buildBeforeAfterCard(
                isDark: isDark,
                beforeBytes: beforeBytes,
                afterBytes: afterBytes,
                savedBytes: savedBytes,
                savedPercent: savedPercent,
                afterRatio: afterRatio,
              ),
              const SizedBox(height: 20),

              // 3. Compression Quality Slider
              Row(
                children: [
                  Text(
                    'Compression Quality: ${_quality.round()}%',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const Spacer(),
                  if (_estimating)
                    const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                ],
              ),
              Slider(
                value: _quality,
                min: 20,
                max: 95,
                divisions: 15,
                onChanged: _selectedFile == null
                    ? null
                    : (val) {
                        setState(() => _quality = val);
                        _scheduleEstimate();
                      },
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Low (25%)', style: Theme.of(context).textTheme.bodySmall),
                  Text('Balanced (75%)', style: Theme.of(context).textTheme.bodySmall),
                  Text('High (90%)', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _qualityDescription,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 20),

              // 4. Target Settings Chips
              Text(
                'Target Settings',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _settingChip(
                    isDark: isDark,
                    label: _format == OutputFormat.jpeg ? 'Format: JPEG' : 'Format: PDF',
                    icon: Icons.swap_horiz_rounded,
                    onTap: _toggleFormat,
                  ),
                  _settingChip(
                    isDark: isDark,
                    label: _resolutionLabel,
                    icon: Icons.aspect_ratio_rounded,
                    onTap: _cycleResolution,
                  ),
                  _settingChip(
                    isDark: isDark,
                    label: 'Non-Destructive [✓]',
                    icon: Icons.shield_outlined,
                    onTap: null,
                  ),
                ],
              ),
              const SizedBox(height: 26),

              // 5. Primary Animated Compress & Save Button
              TactilePrimaryButton(
                label: _selectedFile == null ? 'Select an Image First' : 'Compress & Save',
                icon: Icons.download_rounded,
                isLoading: _saving,
                loadingText: 'Compressing & Saving...',
                onPressed: _selectedFile == null ? _pickImage : _compressAndSave,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreviewCard(bool isDark) {
    return TactileCard(
      onTap: _pickImage,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.05),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            height: 185,
            width: double.infinity,
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkBg : AppColors.lightSurfaceElevated,
              borderRadius: BorderRadius.circular(14),
            ),
            clipBehavior: Clip.antiAlias,
            child: _selectedFile == null
                ? Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.add_photo_alternate_outlined,
                        size: 42,
                        color: isDark ? AppColors.accentTeal : AppColors.primaryIndigo,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Tap to Select Image',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Original file stays 100% untouched',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  )
                : Image.file(_selectedFile!, fit: BoxFit.contain),
          ),
          if (_selectedFile != null && _imageInfo != null) ...[
            const SizedBox(height: 10),
            Text(
              'Selected: ${p.basename(_selectedFile!.path)} • ${DocuFile.formatBytes(_imageInfo!.sizeBytes)} • ${_imageInfo!.width}×${_imageInfo!.height}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w500,
                  ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBeforeAfterCard({
    required bool isDark,
    required int beforeBytes,
    required int afterBytes,
    required int savedBytes,
    required int savedPercent,
    required double afterRatio,
  }) {
    final trackBg = isDark ? AppColors.darkBg : const Color(0xFFE7E4DC);
    final accent = isDark ? AppColors.accentTeal : AppColors.primaryIndigo;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _selectedFile == null
                ? 'Before: —'
                : 'Before: ${DocuFile.formatBytes(beforeBytes)}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: _selectedFile == null ? 0 : 0.92,
              minHeight: 8,
              backgroundColor: trackBg,
              valueColor: AlwaysStoppedAnimation<Color>(
                isDark ? const Color(0xFF475569) : const Color(0xFF7B8194),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Text(
                'After: ',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              Text(
                _selectedFile == null ? '—' : DocuFile.formatBytes(afterBytes),
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: accent,
                    ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) => Container(
              height: 8,
              width: double.infinity,
              decoration: BoxDecoration(
                color: trackBg,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.centerLeft,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                width: constraints.maxWidth * afterRatio,
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: LinearGradient(
                    colors: isDark
                        ? [AppColors.accentTeal, AppColors.vibrantIndigo]
                        : [AppColors.primaryIndigo, AppColors.vibrantIndigo],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: isDark
                  ? AppColors.darkSurfaceElevated
                  : AppColors.lightSurfaceElevated,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              _selectedFile == null
                  ? 'Select an image to see live savings'
                  : '$savedPercent% Saved (${DocuFile.formatBytes(savedBytes)} recovered)',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: savedPercent > 0
                    ? (isDark ? AppColors.accentTeal : AppColors.lightTextPrimary)
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _settingChip({
    required bool isDark,
    required String label,
    required IconData icon,
    required VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 15,
              color: isDark ? AppColors.accentTeal : AppColors.primaryIndigo,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isDark ? AppColors.darkTextPrimary : AppColors.lightTextPrimary,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}
