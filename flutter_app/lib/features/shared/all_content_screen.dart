import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/content_cards.dart';
import '../teacher/quick_create_fab.dart';
import '../teacher/announcement_sheet.dart';
// -- Data container -----------------------------------------------------------

class AllContentData {
  final List<Map<String, dynamic>> classes;
  final List<Map<String, dynamic>> items;
  const AllContentData({required this.classes, required this.items});
}

// -- Provider -----------------------------------------------------------------

final allContentProvider =
    FutureProvider<AllContentData>((ref) async {
  // Keep data alive across navigation — only invalidate explicitly on mutations.
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final dio = ref.read(dioProvider);
  final isTeacher = ref.watch(authStateProvider).user?.isTeacher ?? false;

  // All network calls in parallel for maximum speed
  final futures = await Future.wait([
    isTeacher
        ? dio.get('/classes/')
        : dio.get('/enrollments/my-classes/'),
    dio.get('/lessons/'),
    dio.get('/quizzes/'),
    dio.get('/announcements/'),
  ]);

  final rawClasses = futures[0].data as List<dynamic>;
  final classes = rawClasses.map((c) {
    final m = Map<String, dynamic>.from(c as Map);
    return <String, dynamic>{
      'id': (isTeacher ? m['id'] : m['class_id']).toString(),
      'name': (isTeacher ? m['name'] : m['class_name']) ?? '',
      'student_count': (isTeacher
              ? m['student_count']
              : m['student_count']) as int? ??
          0,
    };
  }).toList();

  // 2 — Parse results (all fetched in parallel above)
  final flatLessons = (futures[1].data as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();

  final flatQuizzes = (futures[2].data as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
  final flatAnnouncements = (futures[3].data as List)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();

  // 4 — Build unified item list (no duplication possible)
  final items = <Map<String, dynamic>>[];

  for (final l in flatLessons) {
    items.add({
      'type':             'lesson',
      'id':               l['id'],
      'audience_all':     l['audience_all'] ?? false,
      'audience_ids':     l['audience_ids'] ?? [],
      'audience_label':   l['audience_label'] ?? '',
      'audience_classes': l['audience_classes'] ?? [],
      'title':            l['title'] ?? '',
      'description':      l['description'] ?? '',
      'cover_image':      l['cover_image'],
      'published':        l['published']   ?? false,
      'published_at':     l['published_at'],
      'created_at':       l['created_at'],
      'block_count':      l['block_count'] ?? 0,
      'teacher_name':     l['teacher_name'] ?? '',
    });
  }

  for (final q in flatQuizzes) {
    items.add({
      'type':          'quiz',
      'id':            q['id'],
      'class_id':      q['class_id'] ?? '',
      'class_name':    q['class_name'] ?? '',
      'title':         q['title'] ?? '',
      'topic':         q['topic'] ?? '',
      'level':         q['level'] ?? '',
      'description':   q['description'] ?? '',
      'cover_image':   q['cover_image'],
      'question_type':      q['question_type'] ?? '',
      'time_limit_seconds': q['time_limit_seconds'],
      'my_submission':      q['my_submission'],
      'deadline':           q['deadline'],
      'published_at':       q['published_at'],
      'created_at':         q['created_at'] ?? q['published_at'],
    });
  }

  for (final a in flatAnnouncements) {
    items.add({
      'type':         'announcement',
      'id':           a['id'],
      'class_id':     a['class_id'] ?? '',
      'class_name':   a['class_name'] ?? '',
      'title':        a['title'] ?? '',
      'body':         a['body'] ?? '',
      'priority':     a['priority'] ?? 'info',
      'pinned':       a['pinned'] ?? false,
      'audience_all':     a['audience_all'] ?? true,
      'audience_ids':     a['audience_ids'] ?? a['audience'] ?? [],
      'audience_label':   a['audience_label'] ?? a['class_name'] ?? '',
      'audience_classes': a['audience_classes'] ?? [],
      'audience':         a['audience'] ?? [],
      'allow_replies': a['allow_replies'] ?? true,
      'notify':       a['notify'] ?? true,
      'published':    a['published'] ?? false,
      'published_at': a['published_at'],
      'created_at':   a['created_at'],
      'attachment':   a['attachment'],
      'poll':         a['poll'],
    });
  }

  items.sort((a, b) => _itemSortDate(b).compareTo(_itemSortDate(a)));
  return AllContentData(classes: classes, items: items);
});

String _itemSortDate(Map<String, dynamic> item) {
  final type = item['type'] as String;
  if (type == 'quiz') {
    return item['published_at'] as String? ??
        item['created_at'] as String? ??
        '';
  }
  final published = item['published'] as bool?;
  if (published == true) {
    return item['published_at'] as String? ??
        item['created_at'] as String? ??
        '';
  }
  return item['created_at'] as String? ?? '';
}

// -- Screen -------------------------------------------------------------------

class AllContentScreen extends ConsumerStatefulWidget {
  final String? initialTab; // 'lesson' | 'quiz' | 'announcement'
  const AllContentScreen({super.key, this.initialTab});

  @override
  ConsumerState<AllContentScreen> createState() => _AllContentScreenState();
}

class _AllContentScreenState extends ConsumerState<AllContentScreen>
    with SingleTickerProviderStateMixin {
  final _searchCtrl  = TextEditingController();
  final _searchFocus = FocusNode();
  String _query       = '';
  String? _selectedClassId;
  bool _searchVisible = false;

  late final TabController _tabCtrl;
  static const _tabTypes = ['lesson', 'quiz', 'announcement'];

  final Set<String> _deletedIds = {};
  String? _lastTab; // track last applied tab to avoid redundant animateTo

  @override
  void initState() {
    super.initState();
    final initial = _tabTypes.indexOf(widget.initialTab ?? 'lesson');
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: initial < 0 ? 0 : initial,
    );
    _lastTab = widget.initialTab ?? 'lesson';
  }

  @override
  void didUpdateWidget(AllContentScreen old) {
    super.didUpdateWidget(old);
    if (widget.initialTab != old.initialTab && widget.initialTab != null) {
      final idx = _tabTypes.indexOf(widget.initialTab!);
      if (idx >= 0) _tabCtrl.animateTo(idx);
    }
  }

  /// Called from build() to sync tab with current route query param.
  void _syncTabFromRoute(BuildContext context) {
    final tab = GoRouterState.of(context).uri.queryParameters['tab'];
    if (tab != null && tab != _lastTab) {
      final idx = _tabTypes.indexOf(tab);
      if (idx >= 0) {
        _lastTab = tab;
        // schedule after build
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _tabCtrl.animateTo(idx);
        });
      }
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // -- Filtering -------------------------------------------------------------

  List<Map<String, dynamic>> _filterItems(
    List<Map<String, dynamic>> items,
    String contentType,
  ) {
    final q = _query.toLowerCase();
    return items.where((item) {
      if (_deletedIds.contains(item['id'] as String?)) return false;
      final type = item['type'] as String;
      if (type != contentType) return false;
      if (type == 'quiz') {
        if (item['published_at'] == null) return false;
      } else {
        if (item['published'] != true) return false;
      }
      if (_selectedClassId != null) {
        if (type == 'lesson') {
          final ids = (item['audience_ids'] as List<dynamic>? ?? [])
              .map((e) => e.toString()).toList();
          if (!ids.contains(_selectedClassId)) return false;
        } else {
          if (item['class_id'] != _selectedClassId) return false;
        }
      }
      if (q.isNotEmpty) {
        final searchable = item['type'] == 'announcement'
            ? (item['body'] as String? ?? '').toLowerCase()
            : '${item['title'] ?? ''} ${item['description'] ?? ''} ${item['topic'] ?? ''}'
                .toLowerCase();
        if (!searchable.contains(q)) return false;
      }
      return true;
    }).toList();
  }

  // -- Build -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _syncTabFromRoute(context);
    final isTeacher    = ref.watch(authStateProvider).user?.isTeacher ?? false;
    final contentAsync = ref.watch(allContentProvider);

    int draftCount = 0;
    if (isTeacher) {
      final data = contentAsync.whenOrNull(data: (d) => d);
      if (data != null) {
        draftCount = data.items.where((item) {
          if (item['type'] == 'quiz') return item['published_at'] == null;
          return item['published'] == false;
        }).length;
      }
    }

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(
        children: [
          _buildHeader(context, isTeacher, draftCount, contentAsync),
          Expanded(
            child: contentAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error:   (e, _) => _buildError(e),
              data: (data) {
                if (data.classes.isEmpty) return _buildEmpty(isTeacher);
                return Column(
                  children: [
                    // Tabs — Lessons / Quiz / Announcements
                    _buildTabs(),
                    // Search bar — hidden by default
                    AnimatedSize(
                      duration: const Duration(milliseconds: 200),
                      child: _searchVisible
                          ? _buildSearchBar()
                          : const SizedBox.shrink(),
                    ),
                    Expanded(
                      child: TabBarView(
                        controller: _tabCtrl,
                        children: _tabTypes.map((type) {
                          final filtered = _filterItems(data.items, type);
                          if (filtered.isEmpty) return _buildNoResults();
                          return RefreshIndicator(
                            onRefresh: () async =>
                                ref.invalidate(allContentProvider),
                            child: ListView.separated(
                              padding: const EdgeInsets.fromLTRB(
                                  16, 8, 16, 100),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 14),
                              itemBuilder: (_, i) =>
                                  _buildContentCard(filtered[i], isTeacher),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: isTeacher ? _buildFAB(contentAsync) : null,
    );
  }

  // -- Header ----------------------------------------------------------------

  Widget _buildHeader(BuildContext context, bool isTeacher, int draftCount,
      AsyncValue<AllContentData> contentAsync) {
    final hasClassFilter = _selectedClassId != null;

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
        // Title
        const Padding(
          padding: EdgeInsets.only(left: 8),
          child: Text('Content',
              style: TextStyle(
                  color: Colors.white, fontSize: 20,
                  fontWeight: FontWeight.w900, letterSpacing: -0.3)),
        ),
        const Spacer(),

        // ?? Search toggle
        Badge(
          isLabelVisible: _searchVisible && _query.isNotEmpty,
          backgroundColor: Colors.white,
          smallSize: 7,
          child: IconButton(
            icon: Icon(
              _searchVisible ? Icons.search_off_rounded : Icons.search_rounded,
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
        ),

        // ?? Class filter
        Badge(
          isLabelVisible: hasClassFilter,
          backgroundColor: Colors.white,
          smallSize: 7,
          child: IconButton(
            icon: const Icon(Icons.class_rounded, color: Colors.white),
            splashRadius: 20,
            tooltip: 'Filter by class',
            onPressed: () {
              final data = contentAsync.valueOrNull;
              if (data != null) _showClassFilterSheet(data.classes);
            },
          ),
        ),

        // Drafts (teacher only)
        if (isTeacher)
          Badge(
            isLabelVisible: draftCount > 0,
            backgroundColor: AppTheme.accentSpelling,
            label: Text('$draftCount',
                style: const TextStyle(color: Colors.white, fontSize: 10,
                    fontWeight: FontWeight.bold)),
            child: IconButton(
              icon: const Icon(Icons.drafts_outlined, color: Colors.white),
              splashRadius: 20,
              tooltip: 'Drafts',
              onPressed: () => context.push('/teacher/drafts'),
            ),
          ),

        // Notifications
        IconButton(
          icon: const Icon(Icons.notifications_outlined, color: Colors.white),
          splashRadius: 20,
          onPressed: () => context.push('/notifications'),
        ),
      ]),
    );
  }

  // -- Search bar ------------------------------------------------------------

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
            borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
          ),
        ),
      ),
    );
  }

  void _showClassFilterSheet(List<Map<String, dynamic>> classes) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void pick(String? id) {
            setSheet(() {});
            setState(() => _selectedClassId = id);
            Navigator.pop(ctx);
          }

          return Container(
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
                    onPressed: () => pick(null),
                    child: const Text('Clear',
                        style: TextStyle(color: AppTheme.primary)),
                  ),
              ]),
              const SizedBox(height: 12),
              // All classes
              _classListItem(ctx, null, 'All classes',
                  Icons.library_books_rounded, pick),
              for (final c in classes)
                _classListItem(ctx, c['id'] as String,
                    (c['name'] ?? '') as String,
                    Icons.class_rounded, pick),
            ]),
          );
        },
      ),
    );
  }

  Widget _classListItem(BuildContext ctx, String? id, String name,
      IconData icon, void Function(String?) pick) {
    final selected = _selectedClassId == id;
    return InkWell(
      onTap: () => pick(id),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppTheme.surfaceAltAccent : AppTheme.surfaceAlt,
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
            child: Icon(icon, size: 16,
                color: selected ? Colors.white : AppTheme.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(name,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600,
                    color: selected
                        ? AppTheme.primary : AppTheme.primaryDark)),
          ),
          if (selected)
            const Icon(Icons.check_circle_rounded,
                size: 18, color: AppTheme.primary),
        ]),
      ),
    );
  }

  // -- Tabs — All / Lessons / Quiz / Announcements ---------------------------

  Widget _buildTabs() {
    return Container(
      color: Colors.white,
      child: TabBar(
        controller: _tabCtrl,
        isScrollable: true,
        tabAlignment: TabAlignment.center,
        labelPadding: const EdgeInsets.symmetric(horizontal: 26),
        labelColor: AppTheme.primaryDark,
        unselectedLabelColor: Colors.grey,
        indicatorColor: AppTheme.primaryDark,
        indicatorWeight: 3,
        labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        tabs: const [
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.menu_book_rounded, size: 16),
              SizedBox(width: 5),
              Text('Lessons'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.quiz_outlined, size: 16),
              SizedBox(width: 5),
              Text('Quizzes'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.campaign_rounded, size: 16),
              SizedBox(width: 5),
              Text('Posts'),
            ]),
          ),
        ],
      ),
    );
  }

  // -- Content card builder --------------------------------------------------

  Widget _buildContentCard(Map<String, dynamic> item, bool isTeacher) {
    switch (item['type'] as String) {
      case 'lesson':
        return ContentLessonCard(
          item: item,
          isTeacher: isTeacher,
          onView: () => _navigateToLesson(item, isTeacher),
          onEdit: () async {
            final isPublished = item['published'] as bool? ?? false;
            final audienceAll = item['audience_all'] as bool? ?? false;
            final audienceIds = (item['audience_ids'] as List<dynamic>? ?? []);
            String classId = audienceIds.isNotEmpty
                ? audienceIds.first.toString() : '';
            if (classId.isEmpty && audienceAll) {
              final data = ref.read(allContentProvider).valueOrNull;
              if (data != null && data.classes.isNotEmpty) {
                classId = data.classes.first['id'] as String;
              }
            }
            if (classId.isEmpty) return;
            final name = Uri.encodeComponent(
                item['audience_label'] as String? ?? '');
            if (isPublished) {
              // Published ? go to view screen
              await context.push(
                '/teacher/classes/$classId/lessons/${item['id']}?className=$name',
              );
            } else {
              // Draft ? open editor
              await context.push(
                '/teacher/classes/$classId/lessons/${item['id']}/edit?className=$name',
              );
            }
            triggerContentRefresh(ref);
          },
          onDelete: () => _deleteLesson(item),
        );
      case 'quiz':
        return ContentQuizCard(
          item: item,
          isTeacher: isTeacher,
          onTap: () async {
            final quizId = item['id'] as String;
            final res = await context.push(isTeacher
                ? '/teacher/quizzes/$quizId/detail'
                : '/student/quizzes/$quizId/detail');
            if (res == true) {
              setState(() => _deletedIds.add(quizId));
              triggerContentRefresh(ref);
            }
          },
          onEdit: isTeacher
              ? () async {
                  await context.push('/teacher/quizzes/${item['id']}/edit');
                  triggerContentRefresh(ref);
                }
              : null,
          onDelete: isTeacher ? () => _deleteQuiz(item) : null,
        );
      case 'announcement':
        return ContentAnnouncementCard(
          item: item,
          isTeacher: isTeacher,
          onEdit: isTeacher ? () => _editAnnouncement(item) : null,
          onDelete: isTeacher ? () => _deleteAnnouncement(item) : null,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  void _navigateToLesson(Map<String, dynamic> item, bool isTeacher) {
    final lessonId    = item['id'] as String;
    final audienceAll = item['audience_all'] as bool? ?? false;
    final audienceIds = (item['audience_ids'] as List<dynamic>? ?? []);

    String classId = '';
    if (audienceIds.isNotEmpty) {
      classId = audienceIds.first.toString();
    } else if (audienceAll) {
      final data = ref.read(allContentProvider).valueOrNull;
      if (data != null && data.classes.isNotEmpty) {
        classId = data.classes.first['id'] as String;
      }
    }

    if (classId.isEmpty) return;

    context.push(isTeacher
        ? '/teacher/classes/$classId/lessons/$lessonId'
        : '/student/classes/$classId/lessons/$lessonId',
    ).then((result) {
      // If deleted from lesson page, remove immediately
      if (result == true) {
        setState(() => _deletedIds.add(lessonId));
        triggerContentRefresh(ref);
      }
    });
  }

  Future<void> _deleteLesson(Map<String, dynamic> item) async {
    final lessonId    = item['id'] as String;
    final audienceAll = item['audience_all'] as bool? ?? false;
    final audienceIds = (item['audience_ids'] as List<dynamic>? ?? []);
    String classId = audienceIds.isNotEmpty
        ? audienceIds.first.toString()
        : '';
    if (classId.isEmpty && audienceAll) {
      final data = ref.read(allContentProvider).valueOrNull;
      if (data != null && data.classes.isNotEmpty) {
        classId = data.classes.first['id'] as String;
      }
    }
    if (classId.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete lesson?'),
        content: const Text('This action is irreversible.'),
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
    if (ok != true) return;
    // Optimistic removal — item disappears immediately, no reload flash
    setState(() => _deletedIds.add(lessonId));
    try {
      await ref.read(dioProvider).delete('/classes/$classId/lessons/$lessonId/');
      // Silent background sync (does not show loading state)
      triggerContentRefresh(ref);
    } catch (_) {
      // Revert on failure
      setState(() => _deletedIds.remove(lessonId));
    }
  }

  Future<void> _deleteQuiz(Map<String, dynamic> item) async {
    final quizId = item['id'] as String;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Quiz?'),
        content: const Text('All submissions will be permanently deleted.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _deletedIds.add(quizId));
    try {
      await ref.read(dioProvider).delete('/quizzes/$quizId/');
      // Single silent refresh — UI already shows item removed
      triggerContentRefresh(ref);
    } catch (_) {
      setState(() => _deletedIds.remove(quizId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Delete failed. Please try again.'),
          backgroundColor: Colors.red,
        ));
      }
    }
  }

  Future<void> _deleteAnnouncement(Map<String, dynamic> item) async {
    final annId = item['id'] as String? ?? '';
    if (annId.isEmpty) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Announcement?'),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Delete', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _deletedIds.add(annId));
    try {
      await ref.read(dioProvider).delete('/announcements/$annId/');
      // Single silent refresh — UI already shows item removed
      triggerContentRefresh(ref);
    } catch (_) {
      setState(() => _deletedIds.remove(annId));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Delete failed. Please try again.'),
          backgroundColor: Colors.red,
        ));
      }
    }
  }

  Future<void> _editAnnouncement(Map<String, dynamic> item) async {
    final isPublished = item['published'] == true;
    if (isPublished) {
      // Published ? go to detail screen (which has its own Edit button)
      if (mounted) context.push('/announcements/${item['id']}');
      return;
    }
    // Draft ? open the editor sheet directly
    final data = ref.read(allContentProvider).valueOrNull;
    if (data == null) return;
    await showAnnouncementSheet(
      context,
      classes: data.classes,
      existingAnnouncement: item,
      onPosted: () => triggerContentRefresh(ref),
    );
  }

  // -- FAB (teacher) ----------------------------------------------------------

  Widget _buildFAB(AsyncValue<AllContentData> contentAsync) {
    final data = contentAsync.whenOrNull(data: (d) => d);
    if (data == null || data.classes.isEmpty) return const SizedBox.shrink();

    final classes = data.classes;
    final preSelected = _selectedClassId != null
        ? (() {
            final c = classes.firstWhere(
              (c) => c['id'] == _selectedClassId,
              orElse: () => classes.first,
            );
            return {'id': c['id'] as String, 'name': c['name'] as String};
          })()
        : null;

    return QuickCreateFAB(
      classes: classes,
      preSelectedClass: preSelected,
      onCreated: () => triggerContentRefresh(ref),
      onNewClass: () async {
        await context.push('/teacher/classes/new');
        triggerContentRefresh(ref);
      },
    );
  }

  // -- Empty / Error / No results ----------------------------------------------

  Widget _buildEmpty(bool isTeacher) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: AppTheme.surfaceAltAccent,
              borderRadius: BorderRadius.circular(28),
            ),
            child: const Icon(Icons.library_books_outlined,
                size: 44, color: AppTheme.primary),
          ),
          const SizedBox(height: 20),
          const Text('No classes',
              style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark)),
          const SizedBox(height: 8),
          Text(
            isTeacher
                ? 'Create a class to start publishing content'
                : 'Join a class to access content',
            style: const TextStyle(color: Colors.grey, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ]),
      ),
    );
  }

  Widget _buildNoResults() {
    return const Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.search_off_rounded, size: 56, color: AppTheme.border),
        SizedBox(height: 12),
        Text('No results',
            style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppTheme.mutedForeground)),
        SizedBox(height: 6),
        Text('Try a different search or filter',
            style: TextStyle(color: Colors.grey, fontSize: 13)),
      ]),
    );
  }

  Widget _buildError(Object e) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline_rounded, color: Colors.red, size: 48),
          const SizedBox(height: 12),
          Text(e.toString(),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 16),
          FilledButton(
              onPressed: () => ref.invalidate(allContentProvider),
              child: const Text('Retry')),
        ]),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------
// Class badge — prominent label shown at top of every card
// -----------------------------------------------------------------------------

// ignore: unused_element
class _ClassBadge extends StatelessWidget {
  final bool audienceAll;
  final String audienceLabel;
  final List<dynamic> audienceIds;
  final List<Map<String, dynamic>> audienceClasses;
  final bool isTeacher;

  const _ClassBadge({
    required this.audienceAll,
    required this.audienceLabel,
    required this.audienceIds,
    required this.audienceClasses,
    required this.isTeacher,
  });

  void _showSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AudienceSheet(
          classes: audienceClasses, isTeacher: isTeacher),
    );
  }

  @override
  Widget build(BuildContext context) {
    // "All Classes" badge — green
    if (audienceAll) {
      return Row(mainAxisSize: MainAxisSize.min, children: const [
        Icon(Icons.groups_rounded, size: 13, color: AppTheme.scoreHigh),
        SizedBox(width: 5),
        Text('All Classes',
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700,
                color: AppTheme.scoreHigh, letterSpacing: 0.3)),
      ]);
    }

    final count = audienceIds.length;
    if (count == 0) return const SizedBox.shrink();

    // 1 class — show name, tap to open
    if (count == 1) {
      return GestureDetector(
        onTap: () {
          final id = audienceIds.first.toString();
          context.push(isTeacher
              ? '/teacher/classes/$id'
              : '/student/classes/$id');
        },
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.class_rounded, size: 13, color: AppTheme.primary),
          const SizedBox(width: 5),
          Flexible(
            child: Text(audienceLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.w700,
                    color: AppTheme.primary)),
          ),
          const SizedBox(width: 3),
          const Icon(Icons.arrow_forward_ios_rounded,
              size: 10, color: AppTheme.primary),
        ]),
      );
    }

    // N classes — tap to see list
    return GestureDetector(
      onTap: () => _showSheet(context),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.class_rounded, size: 13, color: AppTheme.primary),
        const SizedBox(width: 5),
        Text('$count classes',
            style: const TextStyle(
                fontSize: 12, fontWeight: FontWeight.w700,
                color: AppTheme.primary)),
        const SizedBox(width: 3),
        const Icon(Icons.expand_more_rounded,
            size: 14, color: AppTheme.primary),
      ]),
    );
  }
}

// -----------------------------------------------------------------------------
// -----------------------------------------------------------------------------
// Audience bottom sheet — list of clickable classes
// -----------------------------------------------------------------------------

class _AudienceSheet extends StatelessWidget {
  final List<Map<String, dynamic>> classes;
  final bool isTeacher;

  const _AudienceSheet({required this.classes, required this.isTeacher});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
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
                  child: const Icon(Icons.class_rounded,
                      color: AppTheme.primary, size: 16),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(c['name'] as String? ?? '',
                      style: const TextStyle(fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryDark)),
                ),
                const Icon(Icons.arrow_forward_ios_rounded,
                    size: 13, color: AppTheme.primary),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

// -----------------------------------------------------------------------------


