import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/cache/app_cache.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/comments_section.dart';
import '../../core/widgets/lesson_media.dart';

// -----------------------------------------------------------------------------
// Screen
// -----------------------------------------------------------------------------

class LessonViewScreen extends ConsumerStatefulWidget {
  final String classId;
  final String lessonId;

  const LessonViewScreen({
    super.key,
    required this.classId,
    required this.lessonId,
  });

  @override
  ConsumerState<LessonViewScreen> createState() => _LessonViewScreenState();
}

class _LessonViewScreenState extends ConsumerState<LessonViewScreen> {
  Map<String, dynamic>? _lesson;
  bool _loading = true;
  String? _error;

  final _scrollCtrl = ScrollController();
  final ValueNotifier<double> _readProgress = ValueNotifier(0.0);
  List<_TocEntry> _toc = [];
  QuillController? _quillCtrl;

  String get _cacheKey => 'lesson_detail_${widget.classId}_${widget.lessonId}';

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_onScroll);
    final cached = AppCache.get<Map<String, dynamic>>(_cacheKey);
    if (cached != null) {
      final blocks = (cached['blocks'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final ctrl = _parseQuill(blocks);
      _lesson = cached;
      _quillCtrl = ctrl;
      _toc = _extractToc(ctrl?.document);
      _loading = false;
      _load(silent: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_onScroll);
    _scrollCtrl.dispose();
    _readProgress.dispose();
    _quillCtrl?.dispose();
    super.dispose();
  }

  void _onScroll() {
    final max = _scrollCtrl.position.maxScrollExtent;
    if (max <= 0) return;
    final progress = (_scrollCtrl.offset / max).clamp(0.0, 1.0);
    if ((progress - _readProgress.value).abs() > 0.005) {
      _readProgress.value = progress;
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _lesson == null) {
      setState(() { _loading = true; _error = null; });
    }
    try {
      final resp = await ref
          .read(dioProvider)
          .get('/classes/${widget.classId}/lessons/${widget.lessonId}/');
      final lesson = resp.data as Map<String, dynamic>;
      AppCache.set(_cacheKey, lesson);
      final blocks = (lesson['blocks'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>();
      final ctrl = _parseQuill(blocks);
      if (!mounted) return;
      _quillCtrl?.dispose();
      setState(() {
        _lesson = lesson;
        _quillCtrl = ctrl;
        _toc = _extractToc(ctrl?.document);
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_lesson == null) _error = 'Unable to load the lesson.';
      });
    }
  }

  QuillController? _parseQuill(List<Map<String, dynamic>> blocks) {
    if (blocks.isEmpty) return null;
    final raw = blocks[0]['content'] as String? ?? '';
    if (raw.isEmpty) return null;
    try {
      final ops = jsonDecode(raw) as List<dynamic>;
      final doc = Document.fromJson(ops.cast<Map<String, dynamic>>());
      return QuillController(
          document: doc,
          selection: const TextSelection.collapsed(offset: 0),
          readOnly: true);
    } catch (_) {
      final doc = Document()..insert(0, raw);
      return QuillController(
          document: doc,
          selection: const TextSelection.collapsed(offset: 0),
          readOnly: true);
    }
  }

  List<_TocEntry> _extractToc(Document? doc) {
    if (doc == null) return [];
    final entries = <_TocEntry>[];
    for (final op in doc.toDelta().toList()) {
      final insert = op.data;
      if (insert is! String) continue;
      final attrs = op.attributes;
      if (attrs != null && (attrs['header'] == 2 || attrs['header'] == 3)) {
        final text = insert.replaceAll('\n', '').trim();
        if (text.isNotEmpty) {
          entries.add(_TocEntry(title: text, level: (attrs['header'] as int?) ?? 2));
        }
      }
    }
    return entries;
  }

  Future<void> _publish() async {
    try {
      await ref.read(dioProvider)
          .post('/classes/${widget.classId}/lessons/${widget.lessonId}/publish/');
      _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Lesson published!'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: AppTheme.accentDialogue,
        ));
      }
    } catch (_) {}
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete lesson?'),
        content: const Text('This action is irreversible.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(dioProvider)
          .delete('/classes/${widget.classId}/lessons/${widget.lessonId}/');
      if (mounted) context.pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('Error: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  static String _formatDate(String? iso, bool published) {
    if (iso == null || iso.isEmpty) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      const months = ['Jan','Feb','Mar','Apr','May','Jun',
                      'Jul','Aug','Sep','Oct','Nov','Dec'];
      final label = published ? 'Published on' : 'Modified on';
      return '$label ${dt.day} ${months[dt.month - 1]} ${dt.year}';
    } catch (_) { return ''; }
  }

  // -- Build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
          backgroundColor: AppTheme.background,
          body: const Center(child: CircularProgressIndicator()));
    }
    if (_error != null || _lesson == null) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 48),
          const SizedBox(height: 12),
          Text(_error ?? 'Unknown error', style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 16),
          FilledButton(onPressed: _load, child: const Text('Retry')),
        ])),
      );
    }

    final lesson    = _lesson!;
    final isTeacher = ref.watch(authStateProvider).user?.isTeacher ?? false;
    final published = lesson['published'] as bool? ?? false;

    return Scaffold(
      backgroundColor: AppTheme.background,
      extendBodyBehindAppBar: true,
      body: Stack(children: [
        CustomScrollView(
          controller: _scrollCtrl,
          slivers: [
            // 1 — hero header (matching QuizDetailScreen)
            _buildSliverHeader(lesson, isTeacher, published),
            // 2 — date + classe sous le header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _buildDateClassBar(lesson, isTeacher, published),
              ),
            ),
            // 3 — TOC
            if (_toc.isNotEmpty)
              SliverToBoxAdapter(child: _buildToc()),
            // 4 — contenu
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              sliver: SliverToBoxAdapter(
                child: RepaintBoundary(
                  child: _quillCtrl != null
                      ? _buildQuillContent()
                      : _buildEmptyContent(),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: CommentsSection(
                targetType: 'lesson',
                targetId: widget.lessonId,
                accentColor: AppTheme.accentGrammar,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 60)),
          ],
        ),
        Positioned(
          top: 0, left: 0, right: 0,
          child: ValueListenableBuilder<double>(
            valueListenable: _readProgress,
            builder: (_, val, __) => _ProgressBar(progress: val),
          ),
        ),
      ]),
    );
  }

  // -- Hero Header (matches QuizDetailScreen) --------------------------------

  Widget _buildSliverHeader(
      Map<String, dynamic> lesson, bool isTeacher, bool published) {
    final level       = lesson['level']        as String? ?? '';
    final duration    = lesson['duration_min'] as int?    ?? 0;
    final desc        = lesson['description']  as String? ?? '';
    final coverUrl    = lesson['cover_image']  as String?;
    final hasCover    = coverUrl != null && coverUrl.isNotEmpty;
    final topPad      = MediaQuery.of(context).padding.top;

    return SliverToBoxAdapter(
      child: ClipRRect(
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: hasCover
                  ? ShaderMask(
                      shaderCallback: (rect) => const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black87],
                        stops: [0.3, 1.0],
                      ).createShader(rect),
                      blendMode: BlendMode.darken,
                      child: Image.network(
                        coverUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Container(
                          decoration: const BoxDecoration(
                              gradient: AppTheme.headerGradient),
                        ),
                      ),
                    )
                  : Container(
                      decoration: const BoxDecoration(
                          gradient: AppTheme.headerGradient),
                      child: CustomPaint(
                        painter: HeaderPatternPainter(),
                        child: const SizedBox.expand(),
                      ),
                    ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(18, topPad + 10, 18, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                // Top bar: back button + status/level + menu
                Row(children: [
                  GestureDetector(
                    onTap: () => context.pop(),
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white24),
                      ),
                      child: const Icon(Icons.arrow_back_rounded,
                          color: Colors.white, size: 20),
                    ),
                  ),
                  const Spacer(),
                  if (!published) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF64748B),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.edit_note_rounded,
                              size: 13, color: Colors.white),
                          SizedBox(width: 4),
                          Text(
                            'Draft',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (level.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(36),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withAlpha(55)),
                      ),
                      child: Text(
                        level,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  if (isTeacher)
                    _HeaderMenu(
                      published: published,
                      onEdit: () async {
                        final name = Uri.encodeComponent(
                            lesson['class_name'] as String? ?? '');
                        await context.push(
                          '/teacher/classes/${widget.classId}/lessons/${widget.lessonId}/edit?className=$name',
                        );
                        _load();
                      },
                      onPublish: published ? null : _publish,
                      onDelete: _delete,
                      onToc: _toc.isNotEmpty ? _showTocSheet : null,
                    )
                  else if (_toc.isNotEmpty)
                    GestureDetector(
                      onTap: _showTocSheet,
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white24),
                        ),
                        child: const Icon(Icons.list_rounded,
                            color: Colors.white, size: 20),
                      ),
                    ),
                ]),
                const SizedBox(height: 22),
                // Title
                Text(
                  lesson['title'] ?? '',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: -0.4,
                  ),
                ),
                if (desc.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    desc,
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (duration > 0) ...[
                  const SizedBox(height: 10),
                  Row(children: [
                    const Icon(Icons.access_time_rounded,
                        color: Colors.white70, size: 14),
                    const SizedBox(width: 5),
                    Text(
                      '$duration min',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ]),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }

  // -- Date + classe — sous le header ----------------------------------------

  Widget _buildDateClassBar(
      Map<String, dynamic> lesson, bool isTeacher, bool published) {
    final audienceLabel   = lesson['audience_label']   as String? ?? '';
    final audienceIds     = (lesson['audience_ids']    as List<dynamic>? ?? []);
    final audienceClasses = (lesson['audience_classes'] as List<dynamic>? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final audienceAll     = lesson['audience_all']     as bool? ?? false;
    final singleClassId = audienceIds.length == 1
        ? audienceIds.first.toString()
        : '';
    final dateRaw = published
        ? lesson['published_at'] as String?
        : lesson['created_at']  as String?;
    final dateLabel = _formatDate(dateRaw, published);

    if (dateLabel.isEmpty && audienceLabel.isEmpty && !audienceAll) return const SizedBox.shrink();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8)],
      ),
      child: Row(children: [
        if (dateLabel.isNotEmpty) ...[
          Icon(
            published ? Icons.check_circle_outline_rounded : Icons.schedule_rounded,
            size: 14,
            color: published ? AppTheme.accentDialogue : AppTheme.accentSpelling,
          ),
          const SizedBox(width: 6),
          Text(dateLabel,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: published ? AppTheme.scoreHigh : AppTheme.warningForeground,
              )),
        ],
        const Spacer(),
        if (isTeacher && audienceLabel.isNotEmpty)
          _AudienceViewChip(
            audienceIds:     audienceIds,
            audienceLabel:   audienceLabel,
            clickable:       singleClassId.isNotEmpty,
            audienceClasses: audienceClasses,
            isTeacher:       isTeacher,
            audienceAll:     lesson['audience_all'] as bool? ?? false,
          ),
      ]),
    );
  }

  // -- Quill viewer ----------------------------------------------------------

  Widget _buildQuillContent() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(color: Color(0x0A000000), blurRadius: 10, offset: Offset(0, 3))
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: QuillEditor(
          controller: _quillCtrl!,
          focusNode: FocusNode(canRequestFocus: false),
          scrollController: ScrollController(),
          config: QuillEditorConfig(
            scrollable: false,
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            autoFocus: false,
            expands: false,
            showCursor: false,
            customStyles: _buildStyles(),
            embedBuilders: lessonEmbedBuilders(readOnly: true),
          ),
        ),
      ),
    );
  }

  DefaultStyles _buildStyles() {
    return DefaultStyles(
      h2: DefaultTextBlockStyle(
        const TextStyle(fontSize: 20, fontWeight: FontWeight.w900,
            color: AppTheme.primaryDark, height: 1.3),
        HorizontalSpacing.zero, const VerticalSpacing(20, 4), VerticalSpacing.zero, null),
      h3: DefaultTextBlockStyle(
        const TextStyle(fontSize: 16, fontWeight: FontWeight.w700,
            color: AppTheme.primary, height: 1.4),
        HorizontalSpacing.zero, const VerticalSpacing(14, 2), VerticalSpacing.zero, null),
      paragraph: DefaultTextBlockStyle(
        const TextStyle(fontSize: 15, height: 1.75, color: AppTheme.primaryDark),
        HorizontalSpacing.zero, VerticalSpacing.zero, VerticalSpacing.zero, null),
      bold:   const TextStyle(fontWeight: FontWeight.bold),
      italic: const TextStyle(fontStyle: FontStyle.italic),
      placeHolder: DefaultTextBlockStyle(
        const TextStyle(fontSize: 15, color: AppTheme.mutedForeground, height: 1.75),
        HorizontalSpacing.zero, VerticalSpacing.zero, VerticalSpacing.zero, null),
      quote: DefaultTextBlockStyle(
        const TextStyle(fontSize: 14, height: 1.65,
            color: AppTheme.primaryDark, fontStyle: FontStyle.italic),
        HorizontalSpacing.zero, const VerticalSpacing(10, 10), VerticalSpacing.zero,
        BoxDecoration(
          color: AppTheme.secondary,
          borderRadius: const BorderRadius.only(
              topRight: Radius.circular(8), bottomRight: Radius.circular(8)),
          border: const Border(left: BorderSide(color: AppTheme.accentGrammar, width: 4)),
        )),
      lists: DefaultListBlockStyle(
        const TextStyle(fontSize: 15, height: 1.75, color: AppTheme.primaryDark),
        HorizontalSpacing.zero, VerticalSpacing.zero, VerticalSpacing.zero, null, null),
    );
  }

  Widget _buildEmptyContent() {
    return Container(
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(color: Colors.white,
          borderRadius: BorderRadius.circular(20)),
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: const [
        Icon(Icons.article_outlined, size: 48, color: AppTheme.border),
        SizedBox(height: 12),
        Text('Empty content', style: TextStyle(color: Colors.grey, fontSize: 15)),
      ])),
    );
  }

  // -- TOC inline ------------------------------------------------------------

  Widget _buildToc() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8)],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.format_list_bulleted_rounded,
              size: 16, color: AppTheme.primary),
          const SizedBox(width: 8),
          const Text('In this lesson',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700,
                  color: AppTheme.primaryDark)),
          const Spacer(),
          Text('${_toc.length} sections',
              style: const TextStyle(fontSize: 11, color: Colors.grey)),
        ]),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (int i = 0; i < _toc.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                  color: AppTheme.surfaceAltAccent,
                  borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 18, height: 18,
                  decoration: BoxDecoration(
                      color: AppTheme.accentGrammar, shape: BoxShape.circle),
                  alignment: Alignment.center,
                  child: Text('${i + 1}', style: const TextStyle(
                      fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(width: 6),
                Text(_toc[i].title,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
                        color: AppTheme.primaryDark),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
        ]),
      ]),
    );
  }

  // -- TOC sheet -------------------------------------------------------------

  void _showTocSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => Container(
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: EdgeInsets.fromLTRB(
            20, 14, 20, MediaQuery.of(context).padding.bottom + 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Center(child: Container(width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 16),
          const Row(children: [
            Icon(Icons.format_list_bulleted_rounded,
                color: AppTheme.primary, size: 20),
            SizedBox(width: 8),
            Text('Table of contents',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark)),
          ]),
          const SizedBox(height: 12),
          for (int i = 0; i < _toc.length; i++) ...[
            InkWell(
              onTap: () => Navigator.pop(context),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                    _toc[i].level == 3 ? 20 : 0, 10, 8, 10),
                child: Row(children: [
                  Container(
                    width: 24, height: 24,
                    decoration: BoxDecoration(
                      color: _toc[i].level == 2
                          ? AppTheme.accentGrammar
                          : AppTheme.primary,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text('${i + 1}', style: const TextStyle(
                        fontSize: 11, color: Colors.white,
                        fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(_toc[i].title,
                        style: TextStyle(
                          fontSize: _toc[i].level == 2 ? 15 : 13,
                          fontWeight: _toc[i].level == 2
                              ? FontWeight.w700 : FontWeight.w500,
                          color: AppTheme.primaryDark,
                        )),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: AppTheme.border, size: 18),
                ]),
              ),
            ),
            if (i < _toc.length - 1) const Divider(height: 1, indent: 36),
          ],
        ]),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// TOC entry
// -----------------------------------------------------------------------------

class _TocEntry {
  final String title;
  final int level;
  const _TocEntry({required this.title, required this.level});
}

// -----------------------------------------------------------------------------
// Progress bar
// -----------------------------------------------------------------------------

class _ProgressBar extends StatelessWidget {
  final double progress;
  const _ProgressBar({required this.progress});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 3,
      child: LinearProgressIndicator(
        value: progress,
        backgroundColor: Colors.transparent,
        valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Header chip
// -----------------------------------------------------------------------------

// ignore: unused_element
class _HeaderChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  // ignore: unused_element_parameter
  const _HeaderChip({required this.label, this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
          color: Colors.white.withAlpha(45),
          borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, color: Colors.white70, size: 12),
          const SizedBox(width: 4),
        ],
        Text(label, style: const TextStyle(
            color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

// -----------------------------------------------------------------------------
// Header menu (teacher)
// -----------------------------------------------------------------------------

class _HeaderMenu extends StatelessWidget {
  final bool published;
  final VoidCallback? onEdit;
  final VoidCallback? onPublish;
  final VoidCallback? onDelete;
  final VoidCallback? onToc;

  const _HeaderMenu({
    required this.published,
    this.onEdit, this.onPublish, this.onDelete, this.onToc,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 22),
      splashRadius: 20,
      itemBuilder: (_) => [
        if (onToc != null)
          const PopupMenuItem(value: 'toc', child: Row(children: [
            Icon(Icons.format_list_bulleted_rounded, size: 18, color: AppTheme.primary),
            SizedBox(width: 8), Text('Table of contents'),
          ])),
        const PopupMenuItem(value: 'edit', child: Row(children: [
          Icon(Icons.edit_rounded, size: 18, color: AppTheme.accentGrammar),
          SizedBox(width: 8), Text('Edit'),
        ])),
        if (!published)
          const PopupMenuItem(value: 'publish', child: Row(children: [
            Icon(Icons.publish_rounded, size: 18, color: AppTheme.accentDialogue),
            SizedBox(width: 8), Text('Publish'),
          ])),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'delete', child: Row(children: [
          Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
          SizedBox(width: 8), Text('Delete', style: TextStyle(color: Colors.red)),
        ])),
      ],
      onSelected: (val) {
        if (val == 'toc')    onToc?.call();
        if (val == 'edit')   onEdit?.call();
        if (val == 'publish') onPublish?.call();
        if (val == 'delete') onDelete?.call();
      },
    );
  }
}

// -----------------------------------------------------------------------------
// Audience chip — compact, used in the date/class bar
// -----------------------------------------------------------------------------

class _AudienceViewChip extends StatelessWidget {
  final List<dynamic> audienceIds;
  final String audienceLabel;
  final bool clickable;
  final List<Map<String, dynamic>> audienceClasses;
  final bool isTeacher;
  final bool audienceAll;

  const _AudienceViewChip({
    required this.audienceIds,
    required this.audienceLabel,
    required this.clickable,
    this.audienceClasses = const [],
    this.isTeacher = false,
    this.audienceAll = false,
  });

  void _showSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AudienceListSheet(
          classes: audienceClasses, isTeacher: isTeacher),
    );
  }

  @override
  Widget build(BuildContext context) {
    // audience_all ? chip vert "All"
    if (audienceAll) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSuccess,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.groups_rounded, size: 12, color: AppTheme.scoreHigh),
          SizedBox(width: 5),
          Text('All',
              style: TextStyle(
                  color: AppTheme.scoreHigh,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
        ]),
      );
    }

    final count = audienceIds.length;
    final color = AppTheme.primary;
    final bg    = AppTheme.surfaceAltAccent;

    if (count == 0) return const SizedBox.shrink();

    // 1 classe ? cliquable
    if (count == 1 && clickable) {
      return GestureDetector(
        onTap: () {
          final id = audienceIds.first.toString();
          context.push(isTeacher
              ? '/teacher/classes/$id'
              : '/student/classes/$id');
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.class_outlined, size: 12, color: color),
            const SizedBox(width: 5),
            Text(audienceLabel,
                style: TextStyle(color: color, fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const SizedBox(width: 4),
            Icon(Icons.open_in_new_rounded, size: 10, color: color),
          ]),
        ),
      );
    }

    // N classes ? bottom sheet
    return GestureDetector(
      onTap: () => _showSheet(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.class_outlined, size: 12, color: color),
          const SizedBox(width: 5),
          Text('$count classes',
              style: TextStyle(color: color, fontSize: 12,
                  fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
          Icon(Icons.expand_more_rounded, size: 14, color: color),
        ]),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Audience list bottom sheet
// -----------------------------------------------------------------------------

class _AudienceListSheet extends StatelessWidget {
  final List<Map<String, dynamic>> classes;
  final bool isTeacher;

  const _AudienceListSheet({required this.classes, required this.isTeacher});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
          20, 14, 20, MediaQuery.of(context).padding.bottom + 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Center(
          child: Container(
              width: 40, height: 4,
              decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2))),
        ),
        const SizedBox(height: 16),
        const Row(children: [
          Icon(Icons.class_rounded, color: AppTheme.primary, size: 18),
          SizedBox(width: 8),
          Text('Target classes',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark)),
        ]),
        const SizedBox(height: 12),
        for (final c in classes) ...[
          InkWell(
            onTap: () {
              Navigator.pop(context);
              final id = c['id'] as String;
              context.push(isTeacher
                  ? '/teacher/classes/$id'
                  : '/student/classes/$id');
            },
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceAlt,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.border),
              ),
              child: Row(children: [
                Container(
                  width: 34, height: 34,
                  decoration: BoxDecoration(
                      color: AppTheme.surfaceAltAccent,
                      borderRadius: BorderRadius.circular(10)),
                  child: Icon(Icons.class_rounded,
                      color: AppTheme.primary, size: 16),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(c['name'] as String? ?? '',
                      style: const TextStyle(fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryDark)),
                ),
                Icon(Icons.arrow_forward_ios_rounded,
                    size: 13, color: AppTheme.primary),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

// ignore: unused_element
class _MetaItem extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MetaItem({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: Colors.white70, size: 13),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1)),
    ]);
  }
}


