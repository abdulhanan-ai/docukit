import 'dart:async';
import 'dart:io';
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

  void _openFullScreenPreview() {
    if (_selectedFile == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(p.basename(_selectedFile!.path)),
          ),
          body: Center(
            child: InteractiveViewer(
              minScale: 0.8,
              maxScale: 4.5,
              child: Image.file(_selectedFile!, fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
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
          content: Text(
            'Saved to Downloads/DocuKit (${DocuFile.formatBytes(outputBytes.length)})',
          ),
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

  void _setResolution(ResolutionPreset preset) {
    HapticFeedback.selectionClick();
    setState(() => _resolution = preset);
    _scheduleEstimate();
  }

  void _setFormat(OutputFormat fmt) {
    HapticFeedback.selectionClick();
    setState(() => _format = fmt);
    _scheduleEstimate();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final beforeBytes = _imageInfo?.sizeBytes ?? 0;
    final afterBytes = _compressedPreviewBytes?.length ?? beforeBytes;
    final savedBytes = (beforeBytes - afterBytes).clamp(0, beforeBytes);
    final savedPercent = beforeBytes > 0 ? ((savedBytes / beforeBytes) * 100).round() : 0;
    final afterRatio = beforeBytes > 0 ? (afterBytes / beforeBytes).clamp(0.05, 1.0) : 0.0;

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
              // 1. Image Preview Card (tap to view fullscreen, or pick image)
              _buildPreviewCard(isDark),
              const SizedBox(height: 16),

              // 2. Clean Side-by-Side Before vs After Size Comparison Card
              _buildBeforeAfterCard(
                isDark: isDark,
                beforeBytes: beforeBytes,
                afterBytes: afterBytes,
                savedBytes: savedBytes,
                savedPercent: savedPercent,
                afterRatio: afterRatio,
              ),
              const SizedBox(height: 20),

              // 3. Quality Slider
              Row(
                children: [
                  Text(
                    'Quality: ${_quality.round()}%',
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
                  Text('Small (20%)', style: Theme.of(context).textTheme.bodySmall),
                  Text('Balanced (75%)', style: Theme.of(context).textTheme.bodySmall),
                  Text('High (95%)', style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
              const SizedBox(height: 20),

              // 4. Proper Segmented Resolution Selector
              Text(
                'Resolution',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              _buildSegmentedRow(
                isDark: isDark,
                items: [
                  ('Original', _resolution == ResolutionPreset.original, () => _setResolution(ResolutionPreset.original)),
                  ('HD 1920', _resolution == ResolutionPreset.hd1920, () => _setResolution(ResolutionPreset.hd1920)),
                  ('Compact', _resolution == ResolutionPreset.medium1280, () => _setResolution(ResolutionPreset.medium1280)),
                ],
              ),
              const SizedBox(height: 16),

              // 5. Proper Segmented Output Format Selector
              Text(
                'Output Format',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              _buildSegmentedRow(
                isDark: isDark,
                items: [
                  ('JPEG Image', _format == OutputFormat.jpeg, () => _setFormat(OutputFormat.jpeg)),
                  ('PDF Document', _format == OutputFormat.pdf, () => _setFormat(OutputFormat.pdf)),
                ],
              ),
              const SizedBox(height: 26),

              // 6. Compress & Save Button
              TactilePrimaryButton(
                label: _selectedFile == null ? 'Select an Image First' : 'Compress & Save',
                icon: Icons.download_rounded,
                isLoading: _saving,
                loadingText: 'Saving to Downloads...',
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
      onTap: _selectedFile == null ? _pickImage : _openFullScreenPreview,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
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
                        'Compressed copy saves to Downloads/DocuKit',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(_selectedFile!, fit: BoxFit.contain),
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.65),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.fullscreen_rounded, color: Colors.white, size: 15),
                              SizedBox(width: 4),
                              Text('Full view', style: TextStyle(color: Colors.white, fontSize: 11)),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          if (_selectedFile != null && _imageInfo != null) ...[
            const SizedBox(height: 10),
            Text(
              '${p.basename(_selectedFile!.path)} • ${_imageInfo!.width}×${_imageInfo!.height}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500),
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
    final trackBg = isDark ? AppColors.darkBg : AppColors.lightSurfaceElevated;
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
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Before Stat
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Original', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 3),
                    Text(
                      _selectedFile == null ? '—' : DocuFile.formatBytes(beforeBytes),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                color: isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary,
              ),
              // After Stat
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('Compressed', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 3),
                    Text(
                      _selectedFile == null ? '—' : DocuFile.formatBytes(afterBytes),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Clean Single Ratio Bar showing compressed vs original
          LayoutBuilder(
            builder: (context, constraints) => Container(
              height: 10,
              width: double.infinity,
              decoration: BoxDecoration(
                color: trackBg,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.centerLeft,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                width: _selectedFile == null ? 0 : constraints.maxWidth * afterRatio,
                height: 10,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _selectedFile == null
                    ? 'Select an image to preview savings'
                    : '${DocuFile.formatBytes(savedBytes)} saved',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_selectedFile != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.accentEmerald.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    savedPercent > 0 ? '-$savedPercent% Smaller' : 'Same Size',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.accentEmerald,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedRow({
    required bool isDark,
    required List<(String, bool, VoidCallback)> items,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurfaceElevated,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
        ),
      ),
      child: Row(
        children: items.map((entry) {
          final (label, selected, onTap) = entry;
          return Expanded(
            child: GestureDetector(
              onTap: onTap,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(
                  color: selected
                      ? (isDark ? AppColors.vibrantIndigo : AppColors.primaryIndigo)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected
                          ? Colors.white
                          : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                    ),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
