import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/content_cards.dart';

// ── Provider ──────────────────────────────────────────────────────────────────

final draftsProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final resp = await ref.read(dioProvider).get('/drafts/');
  return Map<String, dynamic>.from(resp.data as Map);
});

// ── Screen ────────────────────────────────────────────────────────────────────

class DraftsScreen extends ConsumerStatefulWidget {
  final String? initialTab;
  const DraftsScreen({super.key, this.initialTab});

  @override
  ConsumerState<DraftsScreen> createState() => _DraftsScreenState();
}

class _DraftsScreenState extends ConsumerState<DraftsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  final _searchCtrl  = TextEditingController();
  final _searchFocus = FocusNode();
  String _query         = '';
  bool _searchVisible   = false;
  String? _selectedClassId;

  static const _tabKeys = ['lessons', 'quizzes', 'announcements'];

  @override
  void initState() {
    super.initState();
    final initial = _tabKeys.indexOf(widget.initialTab ?? 'lessons');
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: initial < 0 ? 0 : initial,
    );
    _tabCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ── Actions ──────────────────────────────────────────────────────────────

  Future<void> _deleteLesson(String classId, String lessonId) async {
    if (await _confirmDelete('delete this lesson') != true) return;
    try {
      await ref.read(dioProvider).delete('/classes/$classId/lessons/$lessonId/');
      ref.invalidate(draftsProvider);
    } catch (_) {
      if (mounted) _showError('Failed to delete lesson.');
    }
  }

  Future<void> _deleteQuiz(String quizId) async {
    if (await _confirmDelete('delete this quiz') != true) return;
    try {
      await ref.read(dioProvider).delete('/quizzes/$quizId/');
      ref.invalidate(draftsProvider);
    } catch (_) {
      if (mounted) _showError('Failed to delete quiz.');
    }
  }

  Future<void> _deleteAnnouncement(String classId, String annId) async {
    if (await _confirmDelete('delete this announcement') != true) return;
    try {
      await ref.read(dioProvider).delete('/announcements/$annId/');
      ref.invalidate(draftsProvider);
    } catch (_) {
      if (mounted) _showError('Failed to delete announcement.');
    }
  }

  void _showError(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: Colors.red,
    ));
  }

  Future<bool?> _confirmDelete(String label) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20)),
          title: const Text('Confirm'),
          content: Text('Are you sure you want to $label?'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Delete',
                    style: TextStyle(color: Colors.red))),
          ],
        ),
      );

  // ── Filter ────────────────────────────────────────────────────────────────

  List<Map<String, dynamic>> _filtered(Map<String, dynamic> data, String tabKey) {
    final list = (data[tabKey] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    final q = _query.toLowerCase();
    return list.where((item) {
      // Class filter
      if (_selectedClassId != null) {
        final cid = item['class_id'] as String? ?? '';
        if (cid != _selectedClassId) return false;
      }
      // Search
      if (q.isEmpty) return true;
      final text = '${item['title'] ?? item['body'] ?? ''} '
              '${item['class_name'] ?? ''}'
          .toLowerCase();
      return text.contains(q);
    }).toList();
  }

  // ── Collect classes from drafts data ──────────────────────────────────────

  List<Map<String, String>> _classesFrom(Map<String, dynamic> data) {
    final seen = <String, String>{};
    for (final key in _tabKeys) {
      for (final item in (data[key] as List<dynamic>? ?? [])) {
        final m = item as Map;
        final id   = (m['class_id']   as String? ?? '');
        final name = (m['class_name'] as String? ?? '');
        if (id.isNotEmpty) seen[id] = name;
      }
    }
    return seen.entries
        .map((e) => {'id': e.key, 'name': e.value})
        .toList();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final draftsAsync = ref.watch(draftsProvider);

    final data = draftsAsync.valueOrNull;
    final lessonCount       = data == null ? 0 : (data['lessons']       as List<dynamic>? ?? []).length;
    final quizCount         = data == null ? 0 : (data['quizzes']       as List<dynamic>? ?? []).length;
    final announcementCount = data == null ? 0 : (data['announcements'] as List<dynamic>? ?? []).length;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        draftsAsync.when(
          data: (data) => _buildHeader(_classesFrom(data)),
          loading: () => _buildHeader([]),
          error: (_, __) => _buildHeader([]),
        ),
        _buildTabs(lessonCount, quizCount, announcementCount),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: _searchVisible ? _buildSearchBar() : const SizedBox.shrink(),
        ),
        Expanded(
          child: draftsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _buildError(e),
            data: (data) => TabBarView(
              controller: _tabCtrl,
              children: _tabKeys.map((tabKey) {
                final items = _filtered(data, tabKey);
                if (items.isEmpty) return _buildEmpty();
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(draftsProvider),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 14),
                    itemBuilder: (_, i) => _buildCard(items[i], tabKey),
                  ),
                );
              }).toList(),
            ),
          ),
        ),
      ]),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _buildHeader(List<Map<String, String>> classes) {
    final hasFilter = _selectedClassId != null;

    return Container(
      padding: EdgeInsets.fromLTRB(
          8, MediaQuery.of(context).padding.top + 8, 8, 14),
      decoration: BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded,
              color: Colors.white, size: 20),
          onPressed: () => context.pop(),
          splashRadius: 20,
        ),
        const Text('Drafts',
            style: TextStyle(
                color: Colors.white, fontSize: 20,
                fontWeight: FontWeight.w900, letterSpacing: -0.3)),
        const Spacer(),
        // Class filter
        if (classes.isNotEmpty)
          Badge(
            isLabelVisible: hasFilter,
            backgroundColor: Colors.white,
            smallSize: 7,
            child: IconButton(
              icon: const Icon(Icons.class_rounded, color: Colors.white),
              splashRadius: 20,
              tooltip: 'Filter by class',
              onPressed: () => _showClassFilter(classes),
            ),
          ),
        // Search toggle
        IconButton(
          icon: Icon(
            _searchVisible
                ? Icons.search_off_rounded
                : Icons.search_rounded,
            color: Colors.white),
          splashRadius: 20,
          onPressed: () {
            setState(() {
              _searchVisible = !_searchVisible;
              if (!_searchVisible) {
                _searchCtrl.clear();
                _query = '';
              } else {
                _searchFocus.requestFocus();
              }
            });
          },
        ),
      ]),
    );
  }

  void _showClassFilter(List<Map<String, String>> classes) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: EdgeInsets.fromLTRB(
              20, 14, 20, MediaQuery.of(ctx).padding.bottom + 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Center(child: Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 16),
            Row(children: [
              const Icon(Icons.class_rounded,
                  color: AppTheme.primary, size: 20),
              const SizedBox(width: 8),
              const Text('Filter by class',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold,
                      color: AppTheme.primaryDark)),
              const Spacer(),
              if (_selectedClassId != null)
                TextButton(
                  onPressed: () {
                    setSheet(() {});
                    setState(() => _selectedClassId = null);
                  },
                  child: const Text('Clear',
                      style: TextStyle(color: AppTheme.primary)),
                ),
            ]),
            const SizedBox(height: 12),
            // All classes
            _classItem(ctx, '', 'All classes',
                Icons.library_books_rounded, setSheet),
            for (final c in classes)
              _classItem(ctx, c['id']!, c['name']!,
                  Icons.class_rounded, setSheet),
          ]),
        ),
      ),
    );
  }

  Widget _classItem(BuildContext ctx, String id, String name,
      IconData icon, StateSetter setSheet) {
    final selected = (id.isEmpty ? _selectedClassId == null
        : _selectedClassId == id);
    return InkWell(
      onTap: () {
        setSheet(() {});
        setState(() => _selectedClassId = id.isEmpty ? null : id);
        Navigator.pop(ctx);
      },
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected
              ? AppTheme.surfaceAltAccent : AppTheme.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? AppTheme.primary : AppTheme.border,
            width: 1.5,
          ),
        ),
        child: Row(children: [
          Container(
            width: 34, height: 34,
            decoration: BoxDecoration(
              color: selected
                  ? AppTheme.primary : AppTheme.surfaceAltAccent,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon,
                size: 16,
                color: selected ? Colors.white : AppTheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(name,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600,
                  color: selected
                      ? AppTheme.primary : AppTheme.primaryDark))),
          if (selected)
            const Icon(Icons.check_circle_rounded,
                size: 18, color: AppTheme.primary),
        ]),
      ),
    );
  }

  // ── Tabs ──────────────────────────────────────────────────────────────────

  Widget _buildTabs(int lessonCount, int quizCount, int announcementCount) {
    return Container(
      color: Colors.white,
      child: TabBar(
        controller: _tabCtrl,
        isScrollable: true,
        tabAlignment: TabAlignment.center,
        labelColor: AppTheme.primaryDark,
        unselectedLabelColor: Colors.grey,
        indicatorColor: AppTheme.primaryDark,
        indicatorWeight: 3,
        labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        tabs: [
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.menu_book_rounded, size: 16),
              const SizedBox(width: 5),
              Text('Lessons ($lessonCount)'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.quiz_outlined, size: 16),
              const SizedBox(width: 5),
              Text('Quizzes ($quizCount)'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.campaign_rounded, size: 16),
              const SizedBox(width: 5),
              Text('Posts ($announcementCount)'),
            ]),
          ),
        ],
      ),
    );
  }

  // ── Search bar ────────────────────────────────────────────────────────────

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      child: TextField(
        controller: _searchCtrl,
        focusNode: _searchFocus,
        onChanged: (v) => setState(() => _query = v),
        decoration: InputDecoration(
          hintText: 'Search…',
          prefixIcon: const Icon(Icons.search_rounded,
              color: AppTheme.primary),
          suffixIcon: _query.isNotEmpty
              ? IconButton(
                  icon: const Icon(Icons.close_rounded, size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    setState(() => _query = '');
                  },
                )
              : null,
          filled: true,
          fillColor: Colors.white,
          contentPadding: const EdgeInsets.symmetric(
              horizontal: 16, vertical: 10),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: const BorderSide(
                color: AppTheme.primary, width: 1.5),
          ),
        ),
      ),
    );
  }

  // ── Card builder ──────────────────────────────────────────────────────────

  Widget _buildCard(Map<String, dynamic> item, String tabKey) {
    switch (tabKey) {
      case 'lessons':
        final classId = item['class_id'] as String? ?? '';
        final className = item['audience_label'] as String? ??
            item['class_name'] as String? ??
            '';
        final encodedName = Uri.encodeComponent(className);
        Future<void> openLesson() async {
          if (classId.isEmpty) return;
          await context.push(
              '/teacher/classes/$classId/lessons/${item['id']}/edit?className=$encodedName');
          ref.invalidate(draftsProvider);
        }

        return ContentLessonCard(
          item: item,
          isTeacher: true,
          onView: classId.isEmpty ? null : openLesson,
          onEdit: classId.isEmpty ? null : openLesson,
          onDelete: () => _deleteLesson(classId, item['id'] as String),
        );

      case 'quizzes':
        Future<void> openQuiz() async {
          await context.push('/teacher/quizzes/${item['id']}/edit');
          ref.invalidate(draftsProvider);
        }

        return ContentQuizCard(
          item: item,
          isTeacher: true,
          onTap: openQuiz,
          onEdit: openQuiz,
          onDelete: () => _deleteQuiz(item['id'] as String),
        );

      case 'announcements':
        return ContentAnnouncementCard(
          item: item,
          isTeacher: true,
          onDelete: () => _deleteAnnouncement(
              item['class_id'] as String? ?? '', item['id'] as String),
        );

      default:
        return const SizedBox.shrink();
    }
  }

  // ── Empty / Error ─────────────────────────────────────────────────────────

  Widget _buildEmpty() => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 88, height: 88,
              decoration: BoxDecoration(
                  color: AppTheme.warningBg,
                  borderRadius: BorderRadius.circular(28)),
              child: const Icon(Icons.drafts_outlined,
                  size: 44, color: AppTheme.accentSpelling),
            ),
            const SizedBox(height: 20),
            const Text('No drafts',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark)),
            const SizedBox(height: 8),
            const Text('Your unpublished content will appear here',
                style: TextStyle(color: Colors.grey, fontSize: 14),
                textAlign: TextAlign.center),
          ]),
        ),
      );

  Widget _buildError(Object e) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline_rounded,
                color: Colors.red, size: 48),
            const SizedBox(height: 12),
            Text(e.toString(),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: () => ref.invalidate(draftsProvider),
                child: const Text('Retry')),
          ]),
        ),
      );
}

// ─────────────────────────────────────────────────────────────────────────────
