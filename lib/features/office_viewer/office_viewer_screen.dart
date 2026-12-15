import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:webview_flutter/webview_flutter.dart';
import '../../core/theme/app_theme.dart';
import '../../services/storage_service.dart';

/// 100% Offline High-Fidelity Visual DOCX & PPTX Viewer powered by bundled
/// docx-preview & pptx-preview inside Android WebView (preserves original layout,
/// fonts, colors, tables, backgrounds, shapes & images as-is) + Markup Highlighter.
class OfficeViewerScreen extends StatefulWidget {
  final File file;

  const OfficeViewerScreen({super.key, required this.file});

  @override
  State<OfficeViewerScreen> createState() => _OfficeViewerScreenState();
}

class _OfficeViewerScreenState extends State<OfficeViewerScreen> {
  late final WebViewController _webController;
  bool _loading = true;
  String? _error;

  // Markup / Highlight overlay state
  bool _markupMode = false;
  Color _markupColor = const Color(0x80FACC15); // Yellow highlighter
  double _strokeWidth = 14.0;
  final List<_MarkupStroke> _strokes = [];
  _MarkupStroke? _activeStroke;

  bool get _isPptx => p.extension(widget.file.path).toLowerCase() == '.pptx';

  @override
  void initState() {
    super.initState();
    _initViewer();
  }

  Future<void> _initViewer() async {
    _webController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFE5E7EB))
      ..addJavaScriptChannel(
        'DocuKitBridge',
        onMessageReceived: (msg) {
          if (!mounted) return;
          if (msg.message == 'RENDERED') {
            setState(() => _loading = false);
          } else if (msg.message.startsWith('ERROR:')) {
            setState(() {
              _loading = false;
              _error = msg.message.substring(6);
            });
          }
        },
      );

    try {
      final bytes = await widget.file.readAsBytes();
      final base64Data = base64Encode(bytes);
      final html = _isPptx
          ? await _buildPptxHtml(base64Data)
          : await _buildDocxHtml(base64Data);

      await _webController.loadHtmlString(html);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Failed to load document: $e';
        });
      }
    }
  }

  Future<String> _buildDocxHtml(String base64Data) async {
    final jszipJs = await rootBundle.loadString('assets/office/jszip.min.js');
    final docxJs = await rootBundle.loadString('assets/office/docx-preview.min.js');

    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=4.0, user-scalable=yes" />
<style>
  * { box-sizing: border-box; }
  html, body {
    margin: 0;
    padding: 0;
    background: #E5E7EB;
    width: 100%;
    overflow-x: auto;
  }
  #container {
    width: 100%;
    padding: 8px 0 32px 0;
  }
  .docx-wrapper {
    background: #E5E7EB !important;
    padding: 10px 0 !important;
    display: flex;
    flex-direction: column;
    align-items: center;
  }
  .docx-page-slot {
    overflow: hidden;
    margin-bottom: 14px;
    box-shadow: 0 4px 16px rgba(0,0,0,0.16);
    background: #ffffff;
  }
  .docx-wrapper > section.docx,
  .docx-page-slot > section.docx {
    box-shadow: none !important;
    margin: 0 !important;
  }
</style>
<script>$jszipJs</script>
<script>$docxJs</script>
</head>
<body>
  <div id="container"></div>
  <script>
    (async function() {
      try {
        const b64 = "$base64Data";
        const binary = atob(b64);
        const len = binary.length;
        const bytes = new Uint8Array(len);
        for (let i = 0; i < len; i++) bytes[i] = binary.charCodeAt(i);
        const container = document.getElementById('container');
        await window.docx.renderAsync(bytes.buffer, container, null, {
          className: "docx",
          inWrapper: true,
          ignoreWidth: false,
          ignoreHeight: false,
          breakPages: true,
          useBase64URL: true
        });
        // Scale each full-width A4 page proportionally to fit phone width cleanly (like a PDF!)
        const sections = Array.from(container.querySelectorAll('section.docx'));
        const vw = Math.max(window.innerWidth - 16, 300);
        sections.forEach(sec => {
          const sw = sec.offsetWidth;
          const sh = sec.offsetHeight;
          if (sw > vw && sw > 0) {
            const scale = vw / sw;
            const slot = document.createElement('div');
            slot.className = 'docx-page-slot';
            slot.style.width = Math.round(sw * scale) + 'px';
            slot.style.height = Math.round(sh * scale) + 'px';
            sec.parentNode.insertBefore(slot, sec);
            slot.appendChild(sec);
            sec.style.transformOrigin = 'top left';
            sec.style.transform = 'scale(' + scale + ')';
          }
        });
        DocuKitBridge.postMessage('RENDERED');
      } catch (err) {
        DocuKitBridge.postMessage('ERROR:' + (err && err.message ? err.message : String(err)));
      }
    })();
  </script>
</body>
</html>
''';
  }

  Future<String> _buildPptxHtml(String base64Data) async {
    final pptxJs = await rootBundle.loadString('assets/office/pptx-preview.umd.js');

    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=4.0, user-scalable=yes" />
<style>
  * { box-sizing: border-box; }
  html, body {
    margin: 0;
    padding: 0;
    background: #111827;
    width: 100%;
    min-height: 100vh;
  }
  #pptx-root {
    width: 100%;
    padding: 12px 8px 36px 8px;
    display: flex;
    flex-direction: column;
    align-items: center;
    gap: 14px;
  }
  .pptx-preview-wrapper {
    background: transparent !important;
    padding: 0 !important;
    width: 100% !important;
    height: auto !important;
    overflow: visible !important;
  }
  .pptx-preview-slide-wrapper {
    margin: 0 auto 14px auto !important;
    border-radius: 8px;
    overflow: hidden;
    box-shadow: 0 6px 20px rgba(0,0,0,0.4);
  }
</style>
<script>$pptxJs</script>
</head>
<body>
  <div id="pptx-root"></div>
  <script>
    (async function() {
      try {
        const b64 = "$base64Data";
        const binary = atob(b64);
        const len = binary.length;
        const bytes = new Uint8Array(len);
        for (let i = 0; i < len; i++) bytes[i] = binary.charCodeAt(i);

        const vw = Math.max(window.innerWidth - 16, 300);
        const vh = Math.round(vw * 9 / 16);
        const root = document.getElementById('pptx-root');

        const previewer = window.pptxPreview.init(root, {
          width: vw,
          height: vh,
          mode: 'list'
        });
        await previewer.preview(bytes.buffer);
        DocuKitBridge.postMessage('RENDERED');
      } catch (err) {
        DocuKitBridge.postMessage('ERROR:' + (err && err.message ? err.message : String(err)));
      }
    })();
  </script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    final name = p.basename(widget.file.path);

    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: _markupMode ? 'Done Marking' : 'Highlight / Mark',
            icon: Icon(
              _markupMode ? Icons.check_circle_rounded : Icons.edit_note_rounded,
              color: _markupMode ? AppColors.accentTeal : null,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              setState(() => _markupMode = !_markupMode);
            },
          ),
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share_rounded),
            onPressed: () => StorageService.shareFile(widget.file),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            if (_markupMode) _buildMarkupToolbar(),
            Expanded(
              child: Stack(
                children: [
                  if (_error != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(_error!, textAlign: TextAlign.center),
                      ),
                    )
                  else
                    WebViewWidget(controller: _webController),
                  // Markup / Highlighter Drawing Overlay
                  if (_strokes.isNotEmpty || _markupMode)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: !_markupMode,
                        child: GestureDetector(
                          onPanStart: (d) {
                            setState(() {
                              _activeStroke = _MarkupStroke(
                                points: [d.localPosition],
                                color: _markupColor,
                                width: _strokeWidth,
                              );
                              _strokes.add(_activeStroke!);
                            });
                          },
                          onPanUpdate: (d) {
                            if (_activeStroke == null) return;
                            setState(() => _activeStroke!.points.add(d.localPosition));
                          },
                          onPanEnd: (_) => _activeStroke = null,
                          child: CustomPaint(
                            painter: _MarkupPainter(_strokes),
                            size: Size.infinite,
                          ),
                        ),
                      ),
                    ),
                  if (_loading)
                    Container(
                      color: Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 0.9),
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            CircularProgressIndicator(strokeWidth: 2.5),
                            SizedBox(height: 12),
                            Text('Rendering original layout...'),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMarkupToolbar() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : AppColors.lightSurface,
        border: Border(
          bottom: BorderSide(color: isDark ? AppColors.darkBorder : AppColors.lightBorder),
        ),
      ),
      child: Row(
        children: [
          _colorDot(const Color(0x80FACC15), 16.0), // Yellow Highlighter
          const SizedBox(width: 8),
          _colorDot(const Color(0x804ADE80), 16.0), // Green Highlighter
          const SizedBox(width: 8),
          _colorDot(const Color(0xFFE11D48), 4.0),  // Red Pen
          const SizedBox(width: 8),
          _colorDot(const Color(0xFF2563EB), 4.0),  // Blue Pen
          const Spacer(),
          IconButton(
            tooltip: 'Undo',
            icon: const Icon(Icons.undo_rounded, size: 20),
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.removeLast()),
          ),
          IconButton(
            tooltip: 'Clear Marks',
            icon: const Icon(Icons.delete_outline_rounded, size: 20, color: AppColors.accentRose),
            onPressed: _strokes.isEmpty
                ? null
                : () => setState(() => _strokes.clear()),
          ),
        ],
      ),
    );
  }

  Widget _colorDot(Color color, double width) {
    final selected = _markupColor == color && _strokeWidth == width;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _markupColor = color;
          _strokeWidth = width;
        });
      },
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 1.0),
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? AppColors.accentTeal : Colors.white,
            width: selected ? 3 : 1.5,
          ),
        ),
      ),
    );
  }
}

class _MarkupStroke {
  final List<Offset> points;
  final Color color;
  final double width;

  _MarkupStroke({required this.points, required this.color, required this.width});
}

class _MarkupPainter extends CustomPainter {
  final List<_MarkupStroke> strokes;

  _MarkupPainter(this.strokes);

  @override
  void paint(Canvas canvas, Size size) {
    for (final stroke in strokes) {
      if (stroke.points.length < 2) continue;
      final paint = Paint()
        ..color = stroke.color
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final path = Path()..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (var i = 1; i < stroke.points.length; i++) {
        path.lineTo(stroke.points[i].dx, stroke.points[i].dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MarkupPainter oldDelegate) => true;
}
