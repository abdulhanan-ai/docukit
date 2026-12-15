import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/animated_widgets.dart';
import '../pdf_viewer/pdf_viewer_screen.dart';
import 'office_viewer_screen.dart';

/// Separate dedicated window (Tab 2) for Word (.docx) & PowerPoint (.pptx) viewing.
class OfficeHubScreen extends StatelessWidget {
  final ThemeController themeController;

  const OfficeHubScreen({super.key, required this.themeController});

  /// Uses FileType.any so Android shows ALL files (Downloads, WhatsApp Documents, Recent)
  /// without hiding .docx/.pptx files saved with generic MIME types.
  Future<void> _pickAndOpen(BuildContext context, List<String> expectedExts) async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.any,
      );
      if (picked == null || picked.path == null || !context.mounted) return;
      final file = File(picked.path!);
      final ext = p.extension(file.path).toLowerCase().replaceFirst('.', '');

      if (ext == 'docx' || ext == 'pptx') {
        Navigator.of(context).push(docuRoute(OfficeViewerScreen(file: file)));
      } else if (ext == 'pdf') {
        Navigator.of(context).push(docuRoute(PdfViewerScreen(initialFile: file)));
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Please select a .${expectedExts.join(' or .')} file (selected .$ext).',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not open file: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      decoration: BoxDecoration(
        gradient: isDark
            ? const RadialGradient(
                center: Alignment(-0.8, -0.75),
                radius: 1.35,
                colors: [
                  Color(0xFF1A1E3D),
                  AppColors.darkBg,
                  Color(0xFF070C17),
                ],
              )
            : null,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Clean Top Bar matching Dashboard
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      'assets/icon/docukit_logo.png',
                      width: 34,
                      height: 34,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Text(
                    'Docs & Slides',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                        ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: isDark ? 'Light Mode' : 'Dark Mode',
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      themeController.toggle();
                    },
                    style: IconButton.styleFrom(
                      backgroundColor: isDark
                          ? AppColors.darkSurface.withValues(alpha: 0.7)
                          : AppColors.lightSurface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                        ),
                      ),
                    ),
                    icon: Icon(
                      isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                      size: 20,
                      color: isDark ? AppColors.accentAmber : AppColors.primaryIndigo,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Open Word assignments and PowerPoint lectures instantly offline.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 22),

              // Card 1: Word Document (.docx)
              StaggeredFadeSlide(
                delayMs: 40,
                child: _buildBigOfficeCard(
                  context: context,
                  isDark: isDark,
                  icon: Icons.description_rounded,
                  badge: 'DOCX',
                  accent: AppColors.accentCyan,
                  title: 'Word Document Viewer',
                  subtitle:
                      'Read .docx assignments, headings, tables & images with adjustable font size and 1-tap PDF export.',
                  onTap: () => _pickAndOpen(context, ['docx']),
                ),
              ),
              const SizedBox(height: 16),

              // Card 2: PowerPoint Slides (.pptx)
              StaggeredFadeSlide(
                delayMs: 120,
                child: _buildBigOfficeCard(
                  context: context,
                  isDark: isDark,
                  icon: Icons.slideshow_rounded,
                  badge: 'PPTX',
                  accent: AppColors.accentAmber,
                  title: 'PowerPoint Slide Viewer',
                  subtitle:
                      'Fast offline .pptx slide deck viewer with slide cards, bullet points, images & PDF export.',
                  onTap: () => _pickAndOpen(context, ['pptx']),
                ),
              ),
              const SizedBox(height: 22),

              // Tip Card: WhatsApp Direct Open
              StaggeredFadeSlide(
                delayMs: 200,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkSurface.withValues(alpha: 0.75)
                        : AppColors.lightSurface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.open_in_new_rounded, color: AppColors.accentTeal),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Tip: Tap any PDF, DOCX, or PPTX in WhatsApp or Files and choose "DocuKit" to open it directly!',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBigOfficeCard({
    required BuildContext context,
    required bool isDark,
    required IconData icon,
    required String badge,
    required Color accent,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return TactileCard(
      onTap: onTap,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: isDark
            ? LinearGradient(
                colors: [
                  AppColors.darkSurfaceElevated.withValues(alpha: 0.92),
                  AppColors.darkSurface,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: isDark ? null : AppColors.lightSurface,
        border: Border.all(
          color: accent.withValues(alpha: isDark ? 0.42 : 0.3),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: isDark ? 0.14 : 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accent, size: 26),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
