import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/announcement_poll.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/active_challenge_banner.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';
import '../../core/cache/app_cache.dart';
import '../../core/providers/badge_providers.dart';
import '../../features/shared/quiz_detail_screen.dart';

class ClassFeedScreen extends ConsumerStatefulWidget {
  final String classId;
  const ClassFeedScreen({super.key, required this.classId});

  @override
  ConsumerState<ClassFeedScreen> createState() => _ClassFeedScreenState();
}

class _ClassFeedScreenState extends ConsumerState<ClassFeedScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  Map<String, dynamic>? _cls;
  List _materials = [], _announcements = [], _lessons = [], _quizzes = [], _students = [];
  bool _loading = true;
  String? _errorMsg;

  String get _cacheKey => 'student_class_${widget.classId}';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    final cached = AppCache.get<Map<String, dynamic>>(_cacheKey);
    if (cached != null) {
      _cls = cached['cls'] as Map<String, dynamic>?;
      _materials = cached['materials'] as List? ?? [];
      _announcements = cached['announcements'] as List? ?? [];
      _lessons = cached['lessons'] as List? ?? [];
      _quizzes = cached['quizzes'] as List? ?? [];
      _students = cached['students'] as List? ?? [];
      _loading = false;
      _load(silent: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _cls == null) {
      setState(() {
        _loading = true;
        _errorMsg = null;
      });
    }
    final dio = ref.read(dioProvider);
    final id = widget.classId;
    try {
      final results = await Future.wait([
        dio.get('/classes/$id/'),
        dio.get('/classes/$id/materials/'),
        dio.get('/classes/$id/announcements/'),
        dio.get('/classes/$id/lessons/'),
        dio.get('/classes/$id/quizzes/'),
        dio.get('/classes/$id/students/'),
      ]);

      final cls = results[0].data is Map
          ? Map<String, dynamic>.from(results[0].data as Map)
          : null;
      final mats = results[1].data is List
          ? results[1].data as List
          : (results[1].data['results'] as List? ?? []);
      final anns = results[2].data is List
          ? results[2].data as List
          : (results[2].data['results'] as List? ?? []);
      final lessons = results[3].data is List
          ? results[3].data as List
          : (results[3].data['results'] as List? ?? []);
      final quizzes = results[4].data is List
          ? results[4].data as List
          : (results[4].data['results'] as List? ?? []);
      final students = results[5].data is List
          ? results[5].data as List
          : (results[5].data['results'] as List? ?? []);

      AppCache.set(_cacheKey, {
        'cls': cls,
        'materials': mats,
        'announcements': anns,
        'lessons': lessons,
        'quizzes': quizzes,
        'students': students,
      });

      if (!mounted) return;
      setState(() {
        _cls = cls;
        _materials = mats;
        _announcements = anns;
        _lessons = lessons;
        _quizzes = quizzes;
        _students = students;
        _loading = false;
        _errorMsg = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_cls == null) _errorMsg = 'Could not load class. Pull to retry.';
      });
    }
  }

  Future<void> _leaveClass() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Leave Class'),
        content: const Text('Your submission history will be preserved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Leave', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await ref.read(dioProvider).delete('/enrollments/${widget.classId}/leave/');
    if (mounted) context.go('/student/dashboard');
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        _buildHeader(topPad),
        _buildTabBar(),
        Consumer(builder: (ctx, ref, _) {
          final challengeAsync = ref.watch(activeChallengeProvider);
          return challengeAsync.whenOrNull(
                data: (challenge) {
                  if (challenge == null) return const SizedBox.shrink();
                  final cid = challenge['class_id']?.toString();
                  if (cid != null && cid.isNotEmpty && cid != widget.classId) {
                    return const SizedBox.shrink();
                  }
                  return ActiveChallengeBanner(
                    challenge: challenge,
                    isTeacher: false,
                  );
                },
              ) ??
              const SizedBox.shrink();
        }),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _errorMsg != null
                  ? ErrorBanner(message: _errorMsg!, onRetry: _load)
                  : TabBarView(
                      controller: _tabCtrl,
                      children: [
                        _PostsTab(
                          announcements: _announcements,
                          materials: _materials,
                          onRefresh: _load,
                        ),
                        _LessonsTab(
                          lessons: _lessons,
                          classId: widget.classId,
                          className: _cls?['name'] as String? ?? '',
                          onRefresh: _load,
                        ),
                        _QuizzesTab(
                          quizzes: _quizzes,
                          onRefresh: _load,
                        ),
                      ],
                    ),
        ),
      ]),
    );
  }

  Widget _buildHeader(double topPad) {
    final cls = _cls ?? {};
    final name = cls['name'] as String? ?? 'Class';
    final teacherName = cls['teacher_name'] as String? ?? '';

    return Container(
      padding: EdgeInsets.fromLTRB(20, topPad + 12, 20, 24),
      decoration: const BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: Colors.white, size: 20),
            onPressed: () => context.pop(),
          ),
          const Spacer(),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, color: Colors.white),
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'leave',
                child: Row(children: [
                  Icon(Icons.exit_to_app, color: Colors.red, size: 18),
                  SizedBox(width: 8),
                  Text('Leave Class', style: TextStyle(color: Colors.red)),
                ]),
              ),
            ],
            onSelected: (v) {
              if (v == 'leave') _leaveClass();
            },
          ),
        ]),
        const SizedBox(height: 4),
        Text(
          name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.bold,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: () =>
                  context.push('/student/classes/${widget.classId}/students-list'),
              child: Row(children: [
                _StudentAvatarStack(students: _students),
                if (_students.isNotEmpty) const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${_students.length} student${_students.length != 1 ? "s" : ""}',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14),
                  ),
                  const Text(
                    'Tap to view all',
                    style: TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ]),
              ]),
            ),
          ),
          if (teacherName.isNotEmpty)
            GlassChip(
              label: teacherName,
              icon: Icons.person_outline_rounded,
            ),
        ]),
      ]),
    );
  }

  Widget _buildTabBar() {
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
              const Icon(Icons.campaign_rounded, size: 16),
              const SizedBox(width: 5),
              Text('Posts (${_announcements.length})'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.menu_book_rounded, size: 16),
              const SizedBox(width: 5),
              Text('Lessons (${_lessons.length})'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.quiz_outlined, size: 16),
              const SizedBox(width: 5),
              Text('Quizzes (${_quizzes.length})'),
            ]),
          ),
        ],
      ),
    );
  }
}

// ── Student avatar stack (matching Teacher ClassDetail) ───────────────────────

class _StudentAvatarStack extends StatelessWidget {
  final List students;
  const _StudentAvatarStack({required this.students});

  @override
  Widget build(BuildContext context) {
    final shown = students.take(4).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      width: 20.0 + shown.length * 20.0,
      height: 36,
      child: Stack(
        children: shown.asMap().entries.map((e) {
          final i = e.key;
          final s = e.value as Map<String, dynamic>;
          final name =
              (s['display_name'] ?? s['username'] ?? s['email'] ?? '?').toString();
          return Positioned(
            left: i * 20.0,
            child: CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white.withAlpha(60),
              child: Text(
                name.isNotEmpty ? name[0].toUpperCase() : '?',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// ── Posts tab (Announcements + Materials, matching Teacher ClassDetail) ──────

class _PostsTab extends StatelessWidget {
  final List announcements;
  final List materials;
  final Future<void> Function() onRefresh;

  const _PostsTab({
    required this.announcements,
    required this.materials,
    required this.onRefresh,
  });

  String? _formatDate(String? iso) {
    if (iso == null) return null;
    try {
      final dt = DateTime.parse(iso).toLocal();
      const m = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      return '${dt.day} ${m[dt.month - 1]}';
    } catch (_) {
      return null;
    }
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'document':
        return Icons.picture_as_pdf_rounded;
      case 'video':
        return Icons.play_circle_outline_rounded;
      case 'link':
        return Icons.link_rounded;
      case 'image':
        return Icons.image_outlined;
      default:
        return Icons.attach_file_rounded;
    }
  }

  Color _colorFor(String type) {
    switch (type) {
      case 'document':
        return AppTheme.accentVocabulary;
      case 'video':
        return AppTheme.accentConjugation;
      case 'link':
        return AppTheme.accentSpelling;
      case 'image':
        return AppTheme.accentGrammar;
      default:
        return AppTheme.primaryDark;
    }
  }

  @override
  Widget build(BuildContext context) {
    final allItems = <Map<String, dynamic>>[
      ...announcements.map((a) => {'type': 'announcement', 'data': a}),
      ...materials.map((m) => {'type': 'material', 'data': m}),
    ];
    allItems.sort((a, b) {
      final da = (a['data']['created_at'] ?? '').toString();
      final db = (b['data']['created_at'] ?? '').toString();
      return db.compareTo(da);
    });

    if (allItems.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(children: const [
          SizedBox(height: 80),
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.campaign_outlined,
                  size: 56, color: AppTheme.emptyIcon),
              SizedBox(height: 12),
              Text('No posts yet',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryDark)),
              SizedBox(height: 4),
              Text('Announcements and files from your teacher appear here.',
                  style:
                      TextStyle(fontSize: 13, color: AppTheme.mutedForeground)),
            ]),
          ),
        ]),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        itemCount: allItems.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final item = allItems[i];
          if (item['type'] == 'announcement') {
            return _buildAnnouncementCard(
                context, Map<String, dynamic>.from(item['data'] as Map));
          }
          return _buildMaterialCard(
              context, Map<String, dynamic>.from(item['data'] as Map));
        },
      ),
    );
  }

  Widget _buildAnnouncementCard(
      BuildContext context, Map<String, dynamic> a) {
    final date = _formatDate(a['created_at']?.toString());
    final title = a['title']?.toString() ?? '';
    final body = a['body']?.toString() ?? '';

    return GestureDetector(
      onTap: () => context.push('/announcements/${a['id']}'),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.softShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.accentAnnounce,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: AppTheme.accentAnnounce.withAlpha(20),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(Icons.campaign_rounded,
                                color: AppTheme.accentAnnounce, size: 16),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Announcement',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.mutedForeground,
                              ),
                            ),
                          ),
                          if (date != null)
                            Text(date,
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.mutedForeground)),
                        ]),
                        const SizedBox(height: 10),
                        if (title.isNotEmpty) ...[
                          Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primaryDark,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                        ],
                        Text(
                          body,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppTheme.primaryDark,
                            height: 1.5,
                          ),
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (a['poll'] is Map) ...[
                          const SizedBox(height: 10),
                          AnnouncementPollCard(
                            announcementId: a['id'].toString(),
                            poll: Map<String, dynamic>.from(a['poll'] as Map),
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMaterialCard(BuildContext context, Map<String, dynamic> m) {
    final type = m['material_type']?.toString() ?? 'link';
    final title = m['title']?.toString() ?? '';
    final date = _formatDate(m['created_at']?.toString());
    final icon = _iconFor(type);
    final color = _colorFor(type);
    final url = m['url']?.toString() ?? '';

    return GestureDetector(
      onTap: () {
        if (url.isEmpty) return;
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: Text(title.isNotEmpty ? title : 'Resource'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Open this link in your browser:',
                    style: TextStyle(color: Colors.grey, fontSize: 13)),
                const SizedBox(height: 10),
                SelectableText(
                  url,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppTheme.accentGrammar,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ],
            ),
            actions: [
              TextButton.icon(
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text('Copy Link'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: url));
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Link copied to clipboard'),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.softShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: color.withAlpha(20),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(icon, color: color, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.primaryDark,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              type.toUpperCase() +
                                  (date != null ? ' · $date' : ''),
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: color,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.open_in_new_rounded, size: 16, color: color),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── Lessons tab ──────────────────────────────────────────────────────────────

class _LessonsTab extends StatelessWidget {
  final List lessons;
  final String classId;
  final String className;
  final Future<void> Function() onRefresh;

  const _LessonsTab({
    required this.lessons,
    required this.classId,
    required this.className,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    if (lessons.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(children: const [
          SizedBox(height: 80),
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.menu_book_outlined,
                  size: 56, color: AppTheme.emptyIcon),
              SizedBox(height: 12),
              Text('No lessons yet',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryDark)),
              SizedBox(height: 4),
              Text('Lessons published by your teacher will appear here.',
                  style:
                      TextStyle(fontSize: 13, color: AppTheme.mutedForeground)),
            ]),
          ),
        ]),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        itemCount: lessons.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final l = Map<String, dynamic>.from(lessons[i] as Map);
          final lessonId = l['id']?.toString() ?? '';
          final title = l['title'] as String? ?? 'Lesson';
          final desc = l['description'] as String?;
          final blockCount = l['block_count'] as int? ?? 0;

          return ArticleCard(
            onTap: () =>
                context.push('/student/classes/$classId/lessons/$lessonId'),
            coverImageUrl: l['cover_image'] as String?,
            coverGradient: CoverGradients.lesson,
            fallbackIcon: Icons.menu_book_rounded,
            coverHeight: 124,
            eyebrow: className.isNotEmpty ? className : 'Lesson',
            eyebrowIcon: Icons.menu_book_rounded,
            eyebrowColor: AppTheme.accentGrammar,
            title: title,
            description: desc,
            footerLeft: Row(children: [
              const Icon(Icons.view_agenda_outlined,
                  size: 13, color: AppTheme.mutedForeground),
              const SizedBox(width: 4),
              Text(
                '$blockCount block${blockCount != 1 ? "s" : ""}',
                style: const TextStyle(
                    fontSize: 12, color: AppTheme.mutedForeground),
              ),
            ]),
            footerRight: const Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: AppTheme.accentGrammar,
            ),
          );
        },
      ),
    );
  }
}

// ── Quizzes tab ──────────────────────────────────────────────────────────────

class _QuizzesTab extends StatelessWidget {
  final List quizzes;
  final Future<void> Function() onRefresh;

  const _QuizzesTab({
    required this.quizzes,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    if (quizzes.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(children: const [
          SizedBox(height: 80),
          Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.quiz_outlined, size: 56, color: AppTheme.emptyIcon),
              SizedBox(height: 12),
              Text('No quizzes yet',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryDark)),
              SizedBox(height: 4),
              Text('Quizzes assigned to this class will appear here.',
                  style:
                      TextStyle(fontSize: 13, color: AppTheme.mutedForeground)),
            ]),
          ),
        ]),
      );
    }

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        itemCount: quizzes.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final q = Map<String, dynamic>.from(quizzes[i] as Map);
          final quizId = q['id']?.toString() ?? '';
          final title = q['title']?.toString() ?? 'Quiz';
          final qType = q['question_type']?.toString() ?? '';
          final timeLimitSeconds = q['time_limit_seconds'] as int?;
          final desc = q['description']?.toString();
          final deadlineStr = q['deadline'] as String?;
          final expired = deadlineStr != null &&
              DateTime.tryParse(deadlineStr)?.isBefore(DateTime.now()) == true;
          final mySub = q['my_submission'] is Map
              ? Map<String, dynamic>.from(q['my_submission'] as Map)
              : null;
          final isDone = mySub != null;
          final myScore = (mySub?['score'] as num?)?.toDouble();

          final String qTypeLabel;
          switch (qType) {
            case 'multiple_choice':
              qTypeLabel = 'MCQ';
            case 'true_false':
              qTypeLabel = 'True / False';
            case 'fill_in_the_blank':
              qTypeLabel = 'Fill Gaps';
            default:
              qTypeLabel = qType;
          }

          return ArticleCard(
            onTap: () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => QuizDetailScreen(quizId: quizId, isTeacher: false))),
            coverImageUrl: q['cover_image'] as String?,
            coverGradient:
                expired ? CoverGradients.expired : CoverGradients.quiz,
            fallbackIcon: Icons.quiz_rounded,
            coverHeight: 124,
            coverTopLeft: isDone
                ? CoverBadge(
                    label: myScore != null
                        ? 'Done · ${myScore.toStringAsFixed(0)}%'
                        : 'Completed',
                    icon: Icons.check_circle_rounded,
                    backgroundColor: AppTheme.successSoft,
                    textColor: AppTheme.scoreHigh,
                  )
                : null,
            eyebrow: expired ? 'Expired' : 'Quiz',
            eyebrowIcon: Icons.quiz_rounded,
            eyebrowColor:
                expired ? AppTheme.mutedForeground : AppTheme.accentQuiz,
            title: title,
            description: desc,
            tags: [
              if (qTypeLabel.isNotEmpty)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceAltAccent,
                    borderRadius: BorderRadius.circular(50),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.checklist_rounded,
                        size: 11, color: AppTheme.accentQuiz),
                    const SizedBox(width: 4),
                    Text(
                      qTypeLabel,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.accentQuiz,
                      ),
                    ),
                  ]),
                ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: timeLimitSeconds != null
                      ? AppTheme.warningBg
                      : AppTheme.secondary,
                  borderRadius: BorderRadius.circular(50),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(
                    Icons.timer_outlined,
                    size: 11,
                    color: timeLimitSeconds != null
                        ? AppTheme.warningForeground
                        : AppTheme.mutedForeground,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    timeLimitSeconds != null
                        ? '${timeLimitSeconds}s / Q'
                        : 'No limit',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: timeLimitSeconds != null
                          ? AppTheme.warningForeground
                          : AppTheme.mutedForeground,
                    ),
                  ),
                ]),
              ),
            ],
            footerLeft: Text(
              isDone
                  ? 'View result'
                  : (expired ? 'Deadline passed' : 'Tap to start quiz'),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDone
                    ? AppTheme.scoreHigh
                    : (expired ? AppTheme.destructive : AppTheme.accentQuiz),
              ),
            ),
            footerRight: Icon(
              Icons.arrow_forward_rounded,
              size: 18,
              color: isDone
                  ? AppTheme.scoreHigh
                  : (expired ? AppTheme.mutedForeground : AppTheme.accentQuiz),
            ),
          );
        },
      ),
    );
  }
}
