import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_theme.dart';
import '../../core/widgets/animated_widgets.dart';
import '../../services/pdf_service.dart';
import '../../services/storage_service.dart';

class PasswordProtectScreen extends StatefulWidget {
  const PasswordProtectScreen({super.key});

  @override
  State<PasswordProtectScreen> createState() => _PasswordProtectScreenState();
}

class _PasswordProtectScreenState extends State<PasswordProtectScreen> {
  File? _selectedPdf;
  final TextEditingController _passwordCtrl = TextEditingController();
  final TextEditingController _confirmCtrl = TextEditingController();
  bool _obscure = true;
  bool _encrypting = false;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPdf() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['pdf'],
      );
      if (result == null || result.files.single.path == null) return;
      setState(() => _selectedPdf = File(result.files.single.path!));
    } catch (e) {
      _showMsg('Could not pick PDF: $e');
    }
  }

  Future<void> _encryptAndSave() async {
    if (_selectedPdf == null) {
      _showMsg('Please select a PDF file first.');
      return;
    }
    final pwd = _passwordCtrl.text.trim();
    final confirm = _confirmCtrl.text.trim();
    if (pwd.length < 4) {
      _showMsg('Password must be at least 4 characters.');
      return;
    }
    if (pwd != confirm) {
      _showMsg('Passwords do not match.');
      return;
    }

    setState(() => _encrypting = true);
    try {
      final lockedBytes = await PdfService.protectPdfWithPassword(
        sourceFile: _selectedPdf!,
        userPassword: pwd,
      );
      final base = p.basenameWithoutExtension(_selectedPdf!.path);
      final saved = await StorageService.saveBytes(
        bytes: lockedBytes,
        baseName: '${base}_protected',
        extension: '.pdf',
      );
      if (!mounted) return;
      setState(() => _encrypting = false);
      HapticFeedback.heavyImpact();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('AES-256 Encrypted: ${p.basename(saved.path)}'),
          action: SnackBarAction(
            label: 'Share',
            onPressed: () => StorageService.shareFile(saved),
          ),
        ),
      );
      _passwordCtrl.clear();
      _confirmCtrl.clear();
    } catch (e) {
      if (mounted) {
        setState(() => _encrypting = false);
        _showMsg('Encryption failed (file may already be locked): $e');
      }
    }
  }

  void _showMsg(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pwdLen = _passwordCtrl.text.length;
    final strength = pwdLen == 0
        ? ''
        : pwdLen < 6
            ? 'Weak'
            : pwdLen < 10
                ? 'Good'
                : 'Strong';
    final strengthColor = pwdLen < 6
        ? AppColors.accentRose
        : pwdLen < 10
            ? AppColors.accentAmber
            : AppColors.accentEmerald;

    return Scaffold(
      appBar: AppBar(title: const Text('Password Protect')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Security Info Banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.accentEmerald.withValues(alpha: isDark ? 0.12 : 0.1),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: AppColors.accentEmerald.withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.verified_user_rounded, color: AppColors.accentEmerald),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'AES-256 bit encryption runs 100% locally on your device. Original file is never modified.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isDark
                                  ? AppColors.darkTextPrimary
                                  : AppColors.lightTextPrimary,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),

              // PDF Picker Card
              TactileCard(
                onTap: _pickPdf,
                padding: const EdgeInsets.all(18),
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
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: AppColors.accentEmerald.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: const Icon(
                        Icons.lock_outline_rounded,
                        color: AppColors.accentEmerald,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _selectedPdf == null
                                ? 'Select PDF to Lock'
                                : p.basename(_selectedPdf!.path),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _selectedPdf == null
                                ? 'Tap to pick any PDF document'
                                : 'Tap to choose another PDF',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Password Inputs
              TextField(
                controller: _passwordCtrl,
                obscureText: _obscure,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Set Password',
                  prefixIcon: const Icon(Icons.key_rounded),
                  suffixIcon: IconButton(
                    icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              if (strength.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text('Strength: ', style: Theme.of(context).textTheme.bodySmall),
                    Text(
                      strength,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: strengthColor,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _confirmCtrl,
                obscureText: _obscure,
                decoration: InputDecoration(
                  labelText: 'Confirm Password',
                  prefixIcon: const Icon(Icons.lock_reset_rounded),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 26),

              TactilePrimaryButton(
                label: 'Encrypt & Save Protected PDF',
                icon: Icons.enhanced_encryption_rounded,
                isLoading: _encrypting,
                loadingText: 'Encrypting with AES-256...',
                onPressed: _selectedPdf == null ? _pickPdf : _encryptAndSave,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
