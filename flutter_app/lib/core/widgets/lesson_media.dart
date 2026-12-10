import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api/api_client.dart';
import '../theme/app_theme.dart';

const int kMaxAttachmentBytes = 15 * 1024 * 1024; // 15 MB

const List<String> kAllowedImageExtensions = ['jpg', 'jpeg', 'png', 'webp', 'gif'];
const List<String> kAllowedDocExtensions = [
  'pdf', 'ppt', 'pptx', 'doc', 'docx', 'xls', 'xlsx', 'txt',
];

String formatFileSize(int? bytes) {
  if (bytes == null || bytes <= 0) return '';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

({IconData icon, Color color, String label}) docStyleForName(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  switch (ext) {
    case 'pdf':
      return (icon: Icons.picture_as_pdf_rounded, color: const Color(0xFFDC2626), label: 'PDF');
    case 'ppt':
    case 'pptx':
      return (icon: Icons.slideshow_rounded, color: const Color(0xFFEA580C), label: 'PPT');
    case 'doc':
    case 'docx':
      return (icon: Icons.description_rounded, color: const Color(0xFF2563EB), label: 'DOC');
    case 'xls':
    case 'xlsx':
      return (icon: Icons.table_chart_rounded, color: const Color(0xFF16A34A), label: 'XLS');
    default:
      return (icon: Icons.insert_drive_file_rounded, color: AppTheme.primaryDark, label: ext.isEmpty ? 'FILE' : ext.toUpperCase());
  }
}

void showFullScreenImage(BuildContext context, {String? url, Uint8List? bytes, String? title}) {
  final resolved = resolveMediaUrl(url);
  if (resolved == null && bytes == null) return;
  showDialog(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.black87,
      insetPadding: const EdgeInsets.all(12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: Stack(children: [
        InteractiveViewer(
          minScale: 0.8,
          maxScale: 4.0,
          child: Center(
            child: bytes != null
                ? Image.memory(bytes, fit: BoxFit.contain)
                : Image.network(resolved!, fit: BoxFit.contain),
          ),
        ),
        Positioned(
          top: 8,
          right: 8,
          child: IconButton(
            onPressed: () => Navigator.of(ctx).pop(),
            icon: const Icon(Icons.close_rounded, color: Colors.white),
            style: IconButton.styleFrom(backgroundColor: Colors.black54),
          ),
        ),
        if (title != null && title.isNotEmpty)
          Positioned(
            left: 16,
            bottom: 14,
            right: 56,
            child: Text(
              title,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ]),
    ),
  );
}

Future<void> openDocument(
  BuildContext context, {
  required String name,
  required String url,
  int? fileSize,
}) async {
  final fullUrl = resolveMediaUrl(url) ?? url;
  if (fullUrl.isEmpty) return;

  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  if (ext == 'pdf' || fullUrl.toLowerCase().endsWith('.pdf')) {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PdfViewerScreen(title: name, url: fullUrl),
      ),
    );
    return;
  }

  final uri = Uri.tryParse(fullUrl);
  if (uri != null && await canLaunchUrl(uri)) {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (launched) return;
  }

  if (context.mounted) {
    showDocumentActionDialog(context, name: name, url: fullUrl, fileSize: fileSize);
  }
}

class PdfViewerScreen extends StatefulWidget {
  final String title;
  final String url;

  const PdfViewerScreen({super.key, required this.title, required this.url});

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  final PdfViewerController _controller = PdfViewerController();
  int _currentPage = 1;
  int _totalPages = 0;
  Uint8List? _pdfBytes;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPdf();
  }

  Future<void> _loadPdf() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final dio = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 45),
      ));
      final resp = await dio.get<List<int>>(
        widget.url,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = resp.data;
      if (bytes == null || bytes.isEmpty) {
        throw Exception('Empty PDF response');
      }
      if (!mounted) return;
      setState(() {
        _pdfBytes = Uint8List.fromList(bytes);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Widget _buildErrorView(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.picture_as_pdf_rounded,
                size: 48, color: AppTheme.destructive),
            const SizedBox(height: 12),
            const Text(
              'Unable to display PDF in-app.',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              style: const TextStyle(
                  fontSize: 12, color: AppTheme.mutedForeground),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            Row(mainAxisSize: MainAxisSize.min, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
                onPressed: _loadPdf,
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: const Text('Open in browser'),
                onPressed: () async {
                  final uri = Uri.tryParse(widget.url);
                  if (uri != null) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
              ),
            ]),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (_totalPages > 0)
              Text(
                'Page $_currentPage / $_totalPages',
                style: const TextStyle(
                    fontSize: 11, color: AppTheme.mutedForeground),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Open externally',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: () async {
              final uri = Uri.tryParse(widget.url);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null || _pdfBytes == null
              ? _buildErrorView(_error ?? 'Unknown error')
              : PdfViewer.data(
                  _pdfBytes!,
                  sourceName: widget.title,
                  controller: _controller,
                  params: PdfViewerParams(
                    onViewerReady: (document, controller) {
                      if (mounted) {
                        setState(() => _totalPages = document.pages.length);
                      }
                    },
                    onPageChanged: (pageNumber) {
                      if (mounted && pageNumber != null) {
                        setState(() => _currentPage = pageNumber);
                      }
                    },
                    errorBannerBuilder:
                        (context, error, stackTrace, documentRef) =>
                            _buildErrorView('$error'),
                  ),
                ),
    );
  }
}

void showDocumentActionDialog(BuildContext context, {required String name, required String url, int? fileSize}) {
  final fullUrl = resolveMediaUrl(url) ?? url;
  final style = docStyleForName(name);
  final sizeLabel = formatFileSize(fileSize);

  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: style.color.withAlpha(24),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(style.icon, color: style.color, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            name,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sizeLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                '${style.label} • $sizeLabel',
                style: const TextStyle(fontSize: 12, color: AppTheme.mutedForeground),
              ),
            ),
          const Text(
            'Copy or open this document link in your browser to view or download:',
            style: TextStyle(fontSize: 12, color: AppTheme.mutedForeground),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
            ),
            child: SelectableText(
              fullUrl,
              style: const TextStyle(
                fontSize: 12,
                color: AppTheme.primary,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.copy_rounded, size: 16),
          label: const Text('Copy Link'),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: fullUrl));
            Navigator.of(ctx).pop();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Document link copied'),
                behavior: SnackBarBehavior.floating,
              ),
            );
          },
        ),
      ],
    ),
  );
}

// ── Quill Embed Builders (100% free, inline in lesson content) ────────────────

List<EmbedBuilder> lessonEmbedBuilders({required bool readOnly}) => [
      LessonImageEmbedBuilder(readOnly: readOnly),
      LessonDocumentEmbedBuilder(readOnly: readOnly),
      LessonFillGapsEmbedBuilder(readOnly: readOnly),
      LessonCustomEmbedFallbackBuilder(readOnly: readOnly),
    ];

class LessonImageEmbedBuilder extends EmbedBuilder {
  final bool readOnly;
  LessonImageEmbedBuilder({required this.readOnly});

  @override
  String get key => BlockEmbed.imageType;

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final rawUrl = embedContext.node.value.data as String? ?? '';
    final url = resolveMediaUrl(rawUrl) ?? rawUrl;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Stack(
        children: [
          GestureDetector(
            onTap: () => showFullScreenImage(context, url: url),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260, minWidth: double.infinity),
                child: Image.network(
                  url,
                  fit: BoxFit.cover,
                  loadingBuilder: (_, child, progress) {
                    if (progress == null) return child;
                    return Container(
                      height: 160,
                      color: AppTheme.surfaceAlt,
                      child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    );
                  },
                  errorBuilder: (_, __, ___) => Container(
                    height: 120,
                    color: AppTheme.surfaceAlt,
                    alignment: Alignment.center,
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.broken_image_outlined, color: AppTheme.mutedForeground),
                        SizedBox(height: 4),
                        Text('Image unavailable', style: TextStyle(fontSize: 12, color: AppTheme.mutedForeground)),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!readOnly)
            Positioned(
              top: 8,
              right: 8,
              child: GestureDetector(
                onTap: () {
                  final offset = embedContext.node.documentOffset;
                  embedContext.controller.replaceText(
                    offset,
                    1,
                    '',
                    TextSelection.collapsed(offset: offset),
                  );
                },
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const BoxDecoration(
                    color: Colors.black54,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.close_rounded, color: Colors.white, size: 16),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class LessonDocumentEmbedBuilder extends EmbedBuilder {
  final bool readOnly;
  LessonDocumentEmbedBuilder({required this.readOnly});

  @override
  String get key => 'attachment';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    Map<String, dynamic> data = {};
    try {
      final raw = embedContext.node.value.data;
      if (raw is String) {
        data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } else if (raw is Map) {
        data = Map<String, dynamic>.from(raw);
      }
    } catch (_) {}

    final name = data['name'] as String? ?? 'Document';
    final url = data['url'] as String? ?? '';
    final size = data['size'] as int?;
    final style = docStyleForName(name);
    final sizeLabel = formatFileSize(size);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: InkWell(
        onTap: () => openDocument(context, name: name, url: url, fileSize: size),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppTheme.surfaceAlt,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: style.color.withAlpha(24),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(style.icon, color: style.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sizeLabel.isEmpty ? style.label : '${style.label} • $sizeLabel',
                      style: const TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
                    ),
                  ],
                ),
              ),
              if (!readOnly)
                IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18, color: AppTheme.mutedForeground),
                  onPressed: () {
                    final offset = embedContext.node.documentOffset;
                    embedContext.controller.replaceText(
                      offset,
                      1,
                      '',
                      TextSelection.collapsed(offset: offset),
                    );
                  },
                )
              else
                const Icon(Icons.open_in_new_rounded, size: 18, color: AppTheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fallback builder if an older lesson saved `CustomBlockEmbed('attachment', ...)`
/// which flutter_quill serializes under type `'custom'`.
class LessonCustomEmbedFallbackBuilder extends EmbedBuilder {
  final bool readOnly;
  LessonCustomEmbedFallbackBuilder({required this.readOnly});

  @override
  String get key => 'custom';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    final raw = embedContext.node.value.data;
    Map<String, dynamic> decoded = {};
    try {
      if (raw is String) {
        final parsed = jsonDecode(raw);
        if (parsed is Map) decoded = Map<String, dynamic>.from(parsed);
      } else if (raw is Map) {
        decoded = Map<String, dynamic>.from(raw);
      }
    } catch (_) {}

    if (decoded.containsKey('attachment')) {
      final inner = decoded['attachment'];
      Map<String, dynamic> data = {};
      try {
        if (inner is String) {
          data = Map<String, dynamic>.from(jsonDecode(inner) as Map);
        } else if (inner is Map) {
          data = Map<String, dynamic>.from(inner);
        }
      } catch (_) {}
      final name = data['name'] as String? ?? 'Document';
      final url = data['url'] as String? ?? '';
      final size = data['size'] as int?;
      final style = docStyleForName(name);
      final sizeLabel = formatFileSize(size);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: InkWell(
          onTap: () => openDocument(context, name: name, url: url, fileSize: size),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAlt,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: style.color.withAlpha(24),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(style.icon, color: style.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.primaryDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      sizeLabel.isEmpty ? style.label : '${style.label} • $sizeLabel',
                      style: const TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.open_in_new_rounded, size: 18, color: AppTheme.primary),
            ]),
          ),
        ),
      );
    }

    return const SizedBox.shrink();
  }
}

// ── Interactive Fill-the-Gaps Embed Builder ───────────────────────────────────

class LessonFillGapsEmbedBuilder extends EmbedBuilder {
  final bool readOnly;
  LessonFillGapsEmbedBuilder({required this.readOnly});

  @override
  String get key => 'fill_gaps';

  @override
  Widget build(BuildContext context, EmbedContext embedContext) {
    Map<String, dynamic> data = {};
    try {
      final raw = embedContext.node.value.data;
      if (raw is String) {
        data = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } else if (raw is Map) {
        data = Map<String, dynamic>.from(raw);
      }
    } catch (_) {}

    final title = data['title'] as String? ?? 'Fill the gaps';
    final items = (data['items'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    if (!readOnly) {
      return _FillGapsEditorCard(
        title: title,
        items: items,
        onEdit: () async {
          final updated = await showEditFillGapsDialog(
            context,
            initialTitle: title,
            initialItems: items,
          );
          if (updated == null) return;
          final offset = embedContext.node.documentOffset;
          embedContext.controller.replaceText(
            offset,
            1,
            BlockEmbed('fill_gaps', jsonEncode(updated)),
            TextSelection.collapsed(offset: offset + 1),
          );
        },
        onDelete: () {
          final offset = embedContext.node.documentOffset;
          embedContext.controller.replaceText(
            offset,
            1,
            '',
            TextSelection.collapsed(offset: offset),
          );
        },
      );
    }

    return _FillGapsInteractiveCard(title: title, items: items);
  }
}

class _FillGapsEditorCard extends StatelessWidget {
  final String title;
  final List<Map<String, dynamic>> items;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _FillGapsEditorCard({
    required this.title,
    required this.items,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.primaryDark,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Edit exercise',
              icon: const Icon(Icons.edit_outlined,
                  size: 17, color: AppTheme.primary),
              onPressed: onEdit,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close_rounded,
                  size: 17, color: AppTheme.mutedForeground),
              onPressed: onDelete,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
            ),
          ]),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: AppTheme.accentConjugation, width: 3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: items.asMap().entries.map((e) {
                final item = e.value;
                final before = item['before'] as String? ?? '';
                final answer = item['answer'] as String? ?? '';
                final after = item['after'] as String? ?? '';
                final hint = item['hint'] as String? ?? '';
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 15,
                        color: AppTheme.primaryDark,
                        height: 1.6,
                      ),
                      children: [
                        TextSpan(
                          text: '${e.key + 1}. ',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: before),
                        TextSpan(
                          text: ' $answer ',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppTheme.accentConjugation,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                        if (hint.isNotEmpty)
                          TextSpan(
                            text: '($hint) ',
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.mutedForeground,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        TextSpan(text: after),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _FillGapsInteractiveCard extends StatefulWidget {
  final String title;
  final List<Map<String, dynamic>> items;
  const _FillGapsInteractiveCard({required this.title, required this.items});

  @override
  State<_FillGapsInteractiveCard> createState() => _FillGapsInteractiveCardState();
}

class _FillGapsInteractiveCardState extends State<_FillGapsInteractiveCard> {
  late final List<TextEditingController> _controllers;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(widget.items.length, (_) => TextEditingController());
  }

  @override
  void dispose() {
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  bool _isItemCorrect(int i) {
    final expected = (widget.items[i]['answer'] as String? ?? '').trim().toLowerCase();
    final actual = _controllers[i].text.trim().toLowerCase();
    return expected.isNotEmpty && actual == expected;
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.items.length;
    final correctCount = _checked
        ? List.generate(total, (i) => _isItemCorrect(i) ? 1 : 0).fold<int>(0, (a, b) => a + b)
        : 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppTheme.primaryDark,
                ),
              ),
            ),
            if (_checked)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: correctCount == total
                      ? AppTheme.successSoft
                      : AppTheme.warningBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$correctCount / $total',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: correctCount == total
                        ? AppTheme.scoreHigh
                        : AppTheme.warningForeground,
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.only(left: 12),
            decoration: const BoxDecoration(
              border: Border(
                left: BorderSide(color: AppTheme.accentConjugation, width: 3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ...widget.items.asMap().entries.map((e) {
                  final i = e.key;
                  final item = e.value;
                  final before = item['before'] as String? ?? '';
                  final answer = item['answer'] as String? ?? '';
                  final after = item['after'] as String? ?? '';
                  final hint = item['hint'] as String? ?? '';
                  final ok = _checked && _isItemCorrect(i);
                  final wrong = _checked && !_isItemCorrect(i);

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            Text(
                              '${i + 1}. $before',
                              style: const TextStyle(
                                fontSize: 15,
                                color: AppTheme.primaryDark,
                                height: 1.6,
                              ),
                            ),
                            SizedBox(
                              width: 112,
                              child: TextField(
                                controller: _controllers[i],
                                enabled: !_checked,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: ok
                                      ? AppTheme.scoreHigh
                                      : wrong
                                          ? AppTheme.destructive
                                          : AppTheme.primaryDark,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: hint.isNotEmpty ? '($hint)' : '______',
                                  hintStyle: const TextStyle(
                                    fontSize: 13,
                                    color: AppTheme.mutedForeground,
                                  ),
                                  contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 4),
                                  filled: ok || wrong,
                                  fillColor: ok
                                      ? AppTheme.successSoft
                                      : wrong
                                          ? AppTheme.destructiveSoft
                                          : null,
                                  border: const UnderlineInputBorder(
                                    borderSide: BorderSide(color: AppTheme.primary),
                                  ),
                                  enabledBorder: const UnderlineInputBorder(
                                    borderSide: BorderSide(color: AppTheme.border, width: 1.5),
                                  ),
                                  disabledBorder: UnderlineInputBorder(
                                    borderSide: BorderSide(
                                      color: ok ? AppTheme.scoreHigh : AppTheme.destructive,
                                      width: 1.5,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (after.isNotEmpty)
                              Text(
                                after,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: AppTheme.primaryDark,
                                  height: 1.6,
                                ),
                              ),
                          ],
                        ),
                        if (wrong)
                          Padding(
                            padding: const EdgeInsets.only(left: 16, top: 2),
                            child: Text(
                              '✓ $answer',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.scoreHigh,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 4),
                if (!_checked)
                  TextButton.icon(
                    onPressed: () => setState(() => _checked = true),
                    icon: const Icon(Icons.fact_check_outlined, size: 16),
                    label: const Text('Check answers',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.accentConjugation,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  )
                else
                  TextButton.icon(
                    onPressed: () {
                      for (final c in _controllers) {
                        c.clear();
                      }
                      setState(() => _checked = false);
                    },
                    icon: const Icon(Icons.refresh_rounded, size: 16),
                    label: const Text('Try again',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.primary,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<Map<String, dynamic>?> showEditFillGapsDialog(
  BuildContext context, {
  String initialTitle = 'Fill the gaps',
  List<Map<String, dynamic>> initialItems = const [],
}) async {
  final titleCtrl = TextEditingController(text: initialTitle);
  final entries = (initialItems.isEmpty
          ? [
              {'before': 'I ', 'answer': 'went', 'after': ' to school yesterday.', 'hint': 'go'},
              {'before': 'They ', 'answer': 'are', 'after': ' happy today.', 'hint': 'be'},
            ]
          : initialItems)
      .map((item) => (
            before: TextEditingController(text: item['before'] as String? ?? ''),
            answer: TextEditingController(text: item['answer'] as String? ?? ''),
            hint: TextEditingController(text: item['hint'] as String? ?? ''),
            after: TextEditingController(text: item['after'] as String? ?? ''),
          ))
      .toList();

  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Fill the Gaps Exercise',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Exercise Title',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 14),
                ...entries.asMap().entries.map((e) {
                  final idx = e.key;
                  final row = e.value;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: Column(children: [
                      Row(children: [
                        Text('Item ${idx + 1}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: AppTheme.primaryDark)),
                        const Spacer(),
                        if (entries.length > 1)
                          GestureDetector(
                            onTap: () => setS(() => entries.removeAt(idx)),
                            child: const Icon(Icons.delete_outline_rounded,
                                size: 17, color: AppTheme.destructive),
                          ),
                      ]),
                      const SizedBox(height: 6),
                      TextField(
                        controller: row.before,
                        decoration: const InputDecoration(
                            labelText: 'Before blank', isDense: true),
                      ),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: row.answer,
                            decoration: const InputDecoration(
                                labelText: 'Correct answer *', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: row.hint,
                            decoration: const InputDecoration(
                                labelText: 'Hint (optional)', isDense: true),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 6),
                      TextField(
                        controller: row.after,
                        decoration: const InputDecoration(
                            labelText: 'After blank', isDense: true),
                      ),
                    ]),
                  );
                }),
                TextButton.icon(
                  onPressed: () => setS(() {
                    entries.add((
                      before: TextEditingController(),
                      answer: TextEditingController(),
                      hint: TextEditingController(),
                      after: TextEditingController(),
                    ));
                  }),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add Item'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final valid = entries
                  .where((r) => r.answer.text.trim().isNotEmpty)
                  .map((r) => {
                        'before': r.before.text,
                        'answer': r.answer.text.trim(),
                        'hint': r.hint.text.trim(),
                        'after': r.after.text,
                      })
                  .toList();
              if (valid.isEmpty) return;
              Navigator.of(ctx).pop({
                'title': titleCtrl.text.trim().isEmpty
                    ? 'Fill the gaps'
                    : titleCtrl.text.trim(),
                'items': valid,
              });
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

// ── Single Attachment Card for Announcements ──────────────────────────────────

class AttachmentPreviewCard extends StatelessWidget {
  final Map<String, dynamic>? attachment;
  final Uint8List? localBytes;
  final String? localName;
  final String? localType;
  final VoidCallback? onRemove;
  final bool darkBackground;

  const AttachmentPreviewCard({
    super.key,
    this.attachment,
    this.localBytes,
    this.localName,
    this.localType,
    this.onRemove,
    this.darkBackground = false,
  });

  @override
  Widget build(BuildContext context) {
    final isImage = (localType ?? attachment?['file_type'] as String? ?? 'document') == 'image';
    final name = localName ?? attachment?['name'] as String? ?? 'Attachment';
    final url = attachment?['url'] as String? ?? '';
    final size = localBytes?.length ?? attachment?['file_size'] as int?;

    if (isImage) {
      final resolved = resolveMediaUrl(url);
      return Stack(
        children: [
          GestureDetector(
            onTap: () => showFullScreenImage(context, url: url, bytes: localBytes, title: name),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 160, minWidth: double.infinity),
                child: localBytes != null
                    ? Image.memory(localBytes!, fit: BoxFit.cover)
                    : (resolved != null
                        ? Image.network(resolved, fit: BoxFit.cover)
                        : const SizedBox.shrink()),
              ),
            ),
          ),
          if (onRemove != null)
            Positioned(
              top: 6,
              right: 6,
              child: GestureDetector(
                onTap: onRemove,
                child: Container(
                  padding: const EdgeInsets.all(5),
                  decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                  child: const Icon(Icons.close_rounded, color: Colors.white, size: 15),
                ),
              ),
            ),
        ],
      );
    }

    final style = docStyleForName(name);
    final sizeLabel = formatFileSize(size);
    final bg = darkBackground ? Colors.white.withAlpha(24) : AppTheme.surfaceAlt;
    final borderColor = darkBackground ? Colors.white24 : AppTheme.border;
    final textColor = darkBackground ? Colors.white : AppTheme.primaryDark;
    final subColor = darkBackground ? Colors.white70 : AppTheme.mutedForeground;

    return InkWell(
      onTap: url.isNotEmpty
          ? () => openDocument(context, name: name, url: url, fileSize: size)
          : null,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: darkBackground ? Colors.white.withAlpha(30) : style.color.withAlpha(24),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(style.icon, color: darkBackground ? Colors.white : style.color, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textColor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    sizeLabel.isEmpty ? style.label : '${style.label} • $sizeLabel',
                    style: TextStyle(fontSize: 10, color: subColor),
                  ),
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                icon: Icon(Icons.close_rounded, size: 16, color: subColor),
                onPressed: onRemove,
                visualDensity: VisualDensity.compact,
              )
            else
              Icon(Icons.open_in_new_rounded, size: 16, color: subColor),
          ],
        ),
      ),
    );
  }
}
