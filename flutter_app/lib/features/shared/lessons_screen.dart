import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/cache/app_cache.dart';
import '../../core/widgets/article_card.dart';

class LessonsScreen extends ConsumerStatefulWidget {
  final String classId;
  final String className;
  final bool isTeacher;

  const LessonsScreen({
    super.key,
    required this.classId,
    required this.className,
    required this.isTeacher,
  });

  @override
  ConsumerState<LessonsScreen> createState() => _LessonsScreenState();
}

class _LessonsScreenState extends ConsumerState<LessonsScreen> {
  List<Map<String, dynamic>> _lessons = [];
  bool _loading = true;
  String? _error;

  String get _cacheKey => 'class_lessons_${widget.classId}';

  @override
  void initState() {
    super.initState();
    final cached = AppCache.get<List<Map<String, dynamic>>>(_cacheKey);
    if (cached != null) {
      _lessons = cached;
      _loading = false;
      _load(silent: true);
    } else {
      _load();
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _lessons.isEmpty) {
      setState(() { _loading = true; _error = null; });
    }
    try {
      final r = await ref.read(dioProvider)
          .get('/classes/${widget.classId}/lessons/');
      final data = r.data;
      final list = (data is List ? data : (data['results'] ?? data) as List)
          .cast<Map<String, dynamic>>();
      AppCache.set(_cacheKey, list);
      if (!mounted) return;
      setState(() {
        _lessons = list;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_lessons.isEmpty) _error = 'Could not load lessons.';
      });
    }
  }

  Future<void> _publish(String lessonId) async {
    try {
      await ref.read(dioProvider)
          .post('/classes/${widget.classId}/lessons/$lessonId/publish/');
      _load();
    } catch (_) {}
  }

  Future<void> _delete(String lessonId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete lesson?'),
        content: const Text('This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(dioProvider)
          .delete('/classes/${widget.classId}/lessons/$lessonId/');
      _load();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final published = _lessons.where((l) => l['published'] == true).toList();
    final drafts    = _lessons.where((l) => l['published'] != true).toList();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        _buildHeader(),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? _buildError()
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: _lessons.isEmpty
                          ? _buildEmpty()
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                              children: [
                                if (widget.isTeacher && drafts.isNotEmpty) ...[
                                  _SectionLabel(
                                    label: 'Drafts',
                                    count: drafts.length,
                                    color: AppTheme.accentSpelling,
                                  ),
                                  const SizedBox(height: 8),
                                  for (final l in drafts)
                                    _LessonCard(
                                      lesson: l,
                                      classId: widget.classId,
                                      className: widget.className,
                                      isTeacher: true,
                                      onEdit: () async {
                                        final name = Uri.encodeComponent(widget.className);
                                        await context.push(
                                          '/teacher/classes/${widget.classId}/lessons/${l['id']}/edit?className=$name',
                                        );
                                        _load();
                                      },
                                      onPublish: () => _publish(l['id'] as String),
                                      onDelete: () => _delete(l['id'] as String),
                                    ),
                                  const SizedBox(height: 20),
                                ],
                                _SectionLabel(
                                  label: 'Published',
                                  count: published.length,
                                  color: AppTheme.accentDialogue,
                                ),
                                const SizedBox(height: 8),
                                if (published.isEmpty)
                                  _EmptySection(
                                    message: widget.isTeacher
                                        ? 'No published lessons yet'
                                        : 'No lessons available yet',
                                  )
                                else
                                  for (final l in published)
                                    _LessonCard(
                                      lesson: l,
                                      classId: widget.classId,
                                      className: widget.className,
                                      isTeacher: widget.isTeacher,
                                      onEdit: widget.isTeacher ? () async {
                                        final name = Uri.encodeComponent(widget.className);
                                        // Published ? view screen (has its own Edit button)
                                        await context.push(
                                          '/teacher/classes/${widget.classId}/lessons/${l['id']}?className=$name',
                                        );
                                        _load();
                                      } : null,
                                      onPublish: null,
                                      onDelete: widget.isTeacher
                                          ? () => _delete(l['id'] as String)
                                          : null,
                                    ),
                              ],
                            ),
                    ),
        ),
      ]),
      floatingActionButton: widget.isTeacher
          ? FloatingActionButton.extended(
              heroTag: 'fab_new_lesson',
              onPressed: () async {
                final name = Uri.encodeComponent(widget.className);
                await context.push(
                  '/teacher/classes/${widget.classId}/lessons/new?className=$name',
                );
                _load();
              },
              backgroundColor: AppTheme.primary,
              icon: const Icon(Icons.add_rounded),
              label: const Text('New lesson',
                  style: TextStyle(fontWeight: FontWeight.w600)),
            )
          : null,
    );
  }

  // -- Header ----------------------------------------------------------------

  Widget _buildHeader() {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, MediaQuery.of(context).padding.top + 12, 16, 20),
      decoration: const BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: Colors.white, size: 20),
            onPressed: () => context.pop(),
            splashRadius: 20,
          ),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Lessons',
                  style: TextStyle(color: Colors.white, fontSize: 20,
                      fontWeight: FontWeight.w900)),
              Text(widget.className,
                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ]),
          ),
          // stats badges
          _StatBadge(
              value: _lessons.where((l) => l['published'] == true).length,
              label: 'published',
              color: AppTheme.accentDialogue),
          const SizedBox(width: 8),
          if (widget.isTeacher)
            _StatBadge(
                value: _lessons.where((l) => l['published'] != true).length,
                label: 'drafts',
                color: AppTheme.accentSpelling),
        ]),
      ]),
    );
  }

  Widget _buildError() {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.error_outline_rounded, color: Colors.red, size: 48),
        const SizedBox(height: 12),
        Text(_error!, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 16),
        FilledButton(onPressed: _load, child: const Text('Retry')),
      ]),
    );
  }

  Widget _buildEmpty() {
    return ListView(
      children: [
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.5,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: 80, height: 80,
              decoration: BoxDecoration(
                color: AppTheme.surfaceAltAccent,
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(Icons.menu_book_outlined,
                  size: 40, color: AppTheme.primary),            ),
            const SizedBox(height: 20),
            const Text('No lessons yet',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark)),
            const SizedBox(height: 8),
            Text(
              widget.isTeacher
                  ? 'Tap + to write your first lesson'
                  : 'Your teacher hasn\'t posted any lessons yet',
              style: const TextStyle(color: Colors.grey, fontSize: 14),
              textAlign: TextAlign.center,
            ),
          ]),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Lesson card
// -----------------------------------------------------------------------------

class _LessonCard extends StatelessWidget {
  final Map<String, dynamic> lesson;
  final String classId, className;
  final bool isTeacher;
  final VoidCallback? onEdit, onPublish, onDelete;

  const _LessonCard({
    required this.lesson,
    required this.classId,
    required this.className,
    required this.isTeacher,
    this.onEdit,
    this.onPublish,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final published  = lesson['published'] as bool? ?? false;
    final level      = lesson['level'] as String? ?? '';
    final duration   = lesson['duration_min'] as int? ?? 0;
    final title      = lesson['title'] as String? ?? 'Untitled';
    final desc       = lesson['description'] as String? ?? '';
    final coverImage = lesson['cover_image'] as String?;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ArticleCard(
        onTap: () {
          if (isTeacher) {
            onEdit?.call();
          } else {
            context.push('/student/classes/$classId/lessons/${lesson['id']}');
          }
        },
        coverImageUrl: coverImage,
        coverGradient: published ? CoverGradients.lesson : CoverGradients.expired,
        fallbackIcon: Icons.menu_book_rounded,
        coverTopLeft: published
            ? null
            : const CoverBadge(
                label: 'Draft',
                icon: Icons.edit_note_rounded,
                backgroundColor: Color(0xFF64748B),
                textColor: Colors.white,
              ),
        coverTopRight: level.isNotEmpty ? CoverBadge(label: level) : null,
        eyebrow: className,
        eyebrowIcon: Icons.class_outlined,
        title: title,
        description: desc,
        tags: [
          if (duration > 0)
            _Chip(label: '$duration min', color: AppTheme.primary),
        ],
        footerRight: !isTeacher
            ? const Icon(Icons.arrow_forward_rounded, size: 18, color: AppTheme.primary)
            : null,
        bottomActionBar: isTeacher
            ? Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppTheme.border)),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(children: [
                  _ActionBtn(
                    icon: Icons.edit_rounded,
                    label: 'Edit',
                    color: AppTheme.accentGrammar,
                    onTap: onEdit,
                  ),
                  const SizedBox(width: 8),
                  if (!published && onPublish != null)
                    _ActionBtn(
                      icon: Icons.publish_rounded,
                      label: 'Publish',
                      color: AppTheme.primary,
                      filled: true,
                      onTap: onPublish,
                    ),
                  const Spacer(),
                  if (onDelete != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded,
                          color: AppTheme.destructive, size: 20),
                      onPressed: onDelete,
                      splashRadius: 18,
                      tooltip: 'Delete',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    ),
                ]),
              )
            : null,
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Small helpers
// -----------------------------------------------------------------------------

class _SectionLabel extends StatelessWidget {
  final String label;
  final int count;
  final Color color;
  const _SectionLabel({required this.label, required this.count,
      required this.color});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Container(width: 4, height: 18,
          decoration: BoxDecoration(color: color,
              borderRadius: BorderRadius.circular(2))),
      const SizedBox(width: 8),
      Text(label,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800,
              color: AppTheme.primaryDark)),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
            color: color.withAlpha(26),
            borderRadius: BorderRadius.circular(10)),
        child: Text('$count',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold,
                color: color)),
      ),
    ]);
  }
}

class _EmptySection extends StatelessWidget {
  final String message;
  const _EmptySection({required this.message});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Center(
        child: Text(message,
            style: const TextStyle(color: Colors.grey, fontSize: 13)),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  final Color color;
  // ignore: unused_element_parameter
  final IconData? icon;
  const _Chip({required this.label, required this.color,
    // ignore: unused_element_parameter
    this.icon});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
          color: color.withAlpha(26),
          borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 10, color: color),
          const SizedBox(width: 3),
        ],
        Text(label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700,
                color: color)),
      ]),
    );
  }
}

class _ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool filled;
  final VoidCallback? onTap;
  const _ActionBtn({required this.icon, required this.label,
      required this.color, this.filled = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    if (filled) {
      return FilledButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 14),
        label: Text(label),
        style: FilledButton.styleFrom(
          backgroundColor: color,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 14),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withAlpha(120)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  final int value;
  final String label;
  final Color color;
  const _StatBadge({required this.value, required this.label,
      required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: Colors.white.withAlpha(40),
          borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$value',
            style: TextStyle(color: color, fontSize: 13,
                fontWeight: FontWeight.w900)),
        const SizedBox(width: 4),
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 11)),
      ]),
    );
  }
}

