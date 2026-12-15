import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/animated_widgets.dart';
import '../dashboard/dashboard_screen.dart';
import '../office_viewer/office_hub_screen.dart';
import '../office_viewer/office_viewer_screen.dart';
import '../pdf_viewer/pdf_viewer_screen.dart';

/// Main app shell with 2 dedicated windows (Tools | Docs & Slides)
/// and WhatsApp / File Manager "Open With DocuKit" intent routing.
class MainShell extends StatefulWidget {
  final ThemeController themeController;

  const MainShell({super.key, required this.themeController});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  static const MethodChannel _intentChannel =
      MethodChannel('com.docukit.docukit/intent');

  int _currentIndex = 0;

  @override
  void initState() {
    super.initState();
    _setupIncomingFileIntents();
  }

  Future<void> _setupIncomingFileIntents() async {
    _intentChannel.setMethodCallHandler((call) async {
      if (call.method == 'onFileOpened' && call.arguments is String) {
        _openIncomingFile(call.arguments as String);
      }
    });

    try {
      final initialPath = await _intentChannel.invokeMethod<String>('getInitialFile');
      if (initialPath != null && initialPath.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openIncomingFile(initialPath);
        });
      }
    } catch (_) {
      // Safe fallback when running in widget tests or non-Android platforms
    }
  }

  void _openIncomingFile(String filePath) {
    final file = File(filePath);
    if (!file.existsSync()) return;
    final ext = p.extension(filePath).toLowerCase();

    if (ext == '.pdf') {
      Navigator.of(context).push(docuRoute(PdfViewerScreen(initialFile: file)));
    } else if (ext == '.docx' || ext == '.pptx') {
      Navigator.of(context).push(docuRoute(OfficeViewerScreen(file: file)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: [
          DashboardScreen(themeController: widget.themeController),
          OfficeHubScreen(themeController: widget.themeController),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
          border: Border(
            top: BorderSide(
              color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
            ),
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
            child: Row(
              children: [
                _navItem(
                  index: 0,
                  icon: Icons.grid_view_rounded,
                  label: 'Tools',
                  isDark: isDark,
                ),
                const SizedBox(width: 12),
                _navItem(
                  index: 1,
                  icon: Icons.auto_stories_rounded,
                  label: 'Docs & Slides',
                  isDark: isDark,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _navItem({
    required int index,
    required IconData icon,
    required String label,
    required bool isDark,
  }) {
    final selected = _currentIndex == index;
    final activeColor = isDark ? AppColors.accentTeal : AppColors.primaryIndigo;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          if (_currentIndex != index) {
            HapticFeedback.selectionClick();
            setState(() => _currentIndex = index);
          }
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? activeColor.withValues(alpha: isDark ? 0.16 : 0.12)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 21,
                color: selected
                    ? activeColor
                    : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected
                      ? activeColor
                      : (isDark ? AppColors.darkTextSecondary : AppColors.lightTextSecondary),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
