import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/active_challenge_banner.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_format.dart';
import '../../core/providers/badge_providers.dart';
import 'quick_create_fab.dart';
import 'announcement_sheet.dart';

// -- Providers -----------------------------------------------------------------

final teacherClassesProvider = FutureProvider<List<dynamic>>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final resp = await ref.read(dioProvider).get('/classes/');
  return resp.data as List<dynamic>;
});

/// Loads quizzes + announcements + lessons in full parallel (no sequential await).
final teacherHomeProvider = FutureProvider<_HomeData>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final dio = ref.read(dioProvider);

  // All 4 endpoints in parallel — no sequential waterfall
  final results = await Future.wait([
    dio.get('/classes/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
    dio.get('/quizzes/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
    dio.get('/announcements/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
    dio.get('/lessons/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
  ]);

  final classes       = results[0];
  final quizzes       = results[1].map((q) => Map<String, dynamic>.from(q as Map)).toList();
  final announcements = results[2].map((a) => Map<String, dynamic>.from(a as Map)).toList();
  final lessons       = results[3].map((l) => Map<String, dynamic>.from(l as Map)).toList();

  quizzes.sort((a, b) => (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));
  announcements.sort((a, b) => (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));
  lessons.sort((a, b) => (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));

  // Home shows only published content — drafts are accessible via the Drafts page
  return _HomeData(
    classes: classes,
    recentQuizzes: quizzes
        .where((q) => q['published'] == true).take(6).toList(),
    recentAnnouncements: announcements
        .where((a) => a['published'] == true).take(6).toList(),
    recentLessons: lessons
        .where((l) => l['published'] == true).take(6).toList(),
  );
});

class _HomeData {
  final List<dynamic> classes;
  final List<Map<String, dynamic>> recentQuizzes;
  final List<Map<String, dynamic>> recentAnnouncements;
  final List<Map<String, dynamic>> recentLessons;
  _HomeData({required this.classes, required this.recentQuizzes, required this.recentAnnouncements, required this.recentLessons});
}

// -- Screen --------------------------------------------------------------------

/// Resolves the class ID a lesson belongs to by checking its `target_class`
/// field or matching the `audience_label` against the classes list.
String _resolveLessonClassId(Map<String, dynamic> lesson, List<dynamic> classes) {
  // Direct field first
  final direct = lesson['target_class']?.toString() ?? '';
  if (direct.isNotEmpty) return direct;
  // Fallback: match by audience label
  final label = lesson['audience_label'] as String? ?? '';
  for (final c in classes) {
    if (c is Map && (c['name']?.toString() ?? '') == label) {
      return c['id']?.toString() ?? '';
    }
  }
  // Last resort: first class
  if (classes.isNotEmpty && classes.first is Map) {
    return (classes.first as Map)['id']?.toString() ?? '';
  }
  return '';
}

class TeacherDashboardScreen extends ConsumerWidget {
  const TeacherDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classesAsync = ref.watch(teacherClassesProvider);
    final homeAsync = ref.watch(teacherHomeProvider);
    final classes = classesAsync.whenOrNull(data: (d) => d) ?? [];

    return Scaffold(
      body: Stack(children: [
        RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(teacherClassesProvider);
            ref.invalidate(teacherHomeProvider);
          },
          child: CustomScrollView(
            slivers: [
              // -- Blue header ---------------------------------------------
              SliverToBoxAdapter(child: _buildHeader(context, classesAsync)),

              // -- Classes section -----------------------------------------
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                  child: Row(children: [
                    const Icon(Icons.class_rounded, color: AppTheme.primaryDark, size: 20),
                    const SizedBox(width: 8),
                    const Text('Your Classes',
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryDark)),
                    const Spacer(),
                    classesAsync.maybeWhen(
                      data: (c) => Text('${c.length}',
                          style: const TextStyle(
                              color: AppTheme.primaryDark,
                              fontWeight: FontWeight.bold)),
                      orElse: () => const SizedBox.shrink(),
                    ),
                  ]),
                ),
              ),

              classesAsync.when(
                loading: () => const SliverToBoxAdapter(
                    child: SizedBox(height: 120, child: LoadingCenter())),
                error: (e, _) => SliverToBoxAdapter(
                    child: ErrorBanner(
                        message: e.toString(),
                        onRetry: () => ref.invalidate(teacherClassesProvider))),
                data: (classes) => classes.isEmpty
                    ? SliverToBoxAdapter(child: _emptyClasses())
                    : SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        sliver: SliverList.separated(
                          itemCount: classes.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 12),
                          itemBuilder: (ctx, i) =>
                              _ClassCard(cls: classes[i]),
                        ),
                      ),
              ),

              // -- Recent announcements ------------------------------------
              SliverToBoxAdapter(
                child: homeAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (d) => d.recentAnnouncements.isEmpty
                      ? const SizedBox.shrink()
                      : _SectionBlock(
                          title: 'Recent Announcements',
                          icon: Icons.campaign_rounded,
                          color: AppTheme.accentAnnounce,
                          trailing: _SeeAllBtn(onTap: () => context.go('/teacher/lessons?tab=announcement')),
                          child: _RecentAnnouncementsList(
                            announcements: d.recentAnnouncements,
                            onEdit: (a) async {
                              final isPublished = a['published'] == true;
                              if (isPublished) {
                                // Published ? go to detail screen (which has its own Edit button)
                                if (context.mounted) context.push('/announcements/${a['id']}');
                              } else {
                                // Draft ? open the editor sheet directly
                                final classesResp = await ref.read(dioProvider).get('/classes/');
                                if (!context.mounted) return;
                                await showAnnouncementSheet(
                                  context,
                                  classes: classesResp.data as List<dynamic>,
                                  existingAnnouncement: a,
                                  onPosted: () => triggerContentRefresh(ref),
                                );
                              }
                            },
                            onDelete: (a) async {
                              final annId = a['id']?.toString() ?? '';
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
                              try {
                                await ref.read(dioProvider).delete('/announcements/$annId/');
                                ref.invalidate(teacherHomeProvider);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Delete failed: ${e.toString()}'),
                                      backgroundColor: AppTheme.destructive,
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ),
                ),
              ),

              // -- Recent lessons ------------------------------------------
              SliverToBoxAdapter(
                child: homeAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (d) => d.recentLessons.isEmpty
                      ? const SizedBox.shrink()
                      : _SectionBlock(
                          title: 'Recent Lessons',
                          icon: Icons.menu_book_rounded,
                          color: AppTheme.accentGrammar,
                          trailing: _SeeAllBtn(onTap: () => context.go('/teacher/lessons?tab=lesson')),
                          child: _RecentLessonsList(
                            lessons: d.recentLessons,
                            onEdit: (l) async {
                              final classId = _resolveLessonClassId(l, d.classes);
                              if (classId.isEmpty) return;
                              final isPublished = l['published'] as bool? ?? false;
                              final name = Uri.encodeComponent(
                                  l['audience_label'] as String? ?? '');
                              if (isPublished) {
                                // Published ? go to view screen
                                await context.push(
                                    '/teacher/classes/$classId/lessons/${l['id']}?className=$name');
                              } else {
                                // Draft ? open editor
                                await context.push(
                                    '/teacher/classes/$classId/lessons/${l['id']}/edit?className=$name');
                              }
                              triggerContentRefresh(ref);
                            },
                            onDelete: (l) async {
                              final lessonId = l['id']?.toString() ?? '';
                              final classId = _resolveLessonClassId(l, d.classes);
                              if (lessonId.isEmpty || classId.isEmpty) return;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                  title: const Text('Delete Lesson?'),
                                  content: const Text('This action cannot be undone.'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive),
                                      onPressed: () => Navigator.of(ctx).pop(true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              try {
                                await ref.read(dioProvider).delete('/classes/$classId/lessons/$lessonId/');
                                triggerContentRefresh(ref);
                              } catch (_) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('Delete failed. Please try again.'),
                                      backgroundColor: AppTheme.destructive,
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ),
                ),
              ),

              // -- Recent quizzes ------------------------------------------
              SliverToBoxAdapter(
                child: homeAsync.when(
                  loading: () => const SizedBox.shrink(),
                  error: (_, __) => const SizedBox.shrink(),
                  data: (d) => d.recentQuizzes.isEmpty
                      ? const SizedBox.shrink()
                      : _SectionBlock(
                          title: 'Recent Quizzes',
                          icon: Icons.quiz_rounded,
                          color: AppTheme.accentQuiz,
                          trailing: _SeeAllBtn(onTap: () => context.go('/teacher/lessons?tab=quiz')),
                          child: _RecentQuizzesList(
                            quizzes: d.recentQuizzes,
                            ref: ref,
                            onEdit: (q) async {
                              await context.push('/teacher/quizzes/${q['id']}/edit');
                              triggerContentRefresh(ref);
                            },
                            onDelete: (q) async {
                              final quizId = q['id']?.toString() ?? '';
                              if (quizId.isEmpty) return;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                                  title: const Text('Delete Quiz?'),
                                  content: const Text('All student submissions will also be deleted.'),
                                  actions: [
                                    TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
                                    FilledButton(
                                      style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive),
                                      onPressed: () => Navigator.of(ctx).pop(true),
                                      child: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              try {
                                await ref.read(dioProvider).delete('/quizzes/$quizId/');
                                ref.invalidate(teacherHomeProvider);
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Delete failed: ${e.toString()}'),
                                      backgroundColor: AppTheme.destructive,
                                    ),
                                  );
                                }
                              }
                            },
                          ),
                        ),
                ),
              ),

              // -- Classes section -----------------------------------------
              SliverToBoxAdapter(child: const SizedBox(height: 100)),
            ],
          ),
        ),

        // SpeedDial FAB — bottom right
        Positioned(
          bottom: MediaQuery.of(context).padding.bottom + 16,
          right: 16,
          child: QuickCreateFAB(
            classes: classes,
            onCreated: () => triggerContentRefresh(ref),
            onNewClass: () async {
              await context.push('/teacher/classes/new');
              triggerContentRefresh(ref);
            },
          ),
        ),
      ]),
    );
  }

  Widget _buildHeader(BuildContext context, AsyncValue<List<dynamic>> classesAsync) {
    final topPad = MediaQuery.of(context).padding.top;
    final count = classesAsync.whenOrNull(data: (d) => d.length) ?? 0;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(20, topPad + 20, 20, 24),
      decoration: BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Teacher Dashboard',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.4)),
              SizedBox(height: 2),
              Text('Manage classes, quizzes & content',
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
            ]),
          ),
          // -- Challenge bolt with dot badge ------------------------------
          Consumer(builder: (context, ref, _) {
            final hasChallenge = ref
                .watch(activeChallengeProvider)
                .whenOrNull(data: (c) => c != null) ?? false;
            return _BadgeIconButton(
              icon: Icons.bolt_rounded,
              tooltip: 'Live Challenges',
              hasDot: hasChallenge,
              dotColor: const Color(0xFFFF5252),
              onPressed: () => context.push('/teacher/challenges'),
            );
          }),
          // -- Notifications bell with count badge ------------------------
          Consumer(builder: (context, ref, _) {
            final count = ref
                .watch(unreadNotifCountProvider)
                .whenOrNull(data: (n) => n) ?? 0;
            return _BadgeIconButton(
              icon: Icons.notifications_outlined,
              tooltip: 'Notifications',
              badgeCount: count,
              onPressed: () => context.push('/notifications'),
            );
          }),
        ]),
        if (count > 0) ...[
          const SizedBox(height: 14),
          Row(children: [
            GlassChip(
              label: '$count class${count > 1 ? "es" : ""}',
              icon: Icons.class_rounded,
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _emptyClasses() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
        child: Column(children: [
          const Icon(Icons.class_outlined, size: 64, color: AppTheme.emptyIcon),
          const SizedBox(height: 16),
          const Text('No classes yet',
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.mutedForeground)),
          const SizedBox(height: 8),
          const Text('Tap + to create your first class',
              style: TextStyle(color: Colors.grey)),
        ]),
      ),
    );
  }
}

// -- Section block -------------------------------------------------------------

class _SectionBlock extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final Widget? trailing;
  final Widget child;

  const _SectionBlock({
    required this.title,
    required this.icon,
    required this.color,
    this.trailing,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Text(title,
              style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark)),
          const Spacer(),
          if (trailing != null) trailing!,
        ]),
        const SizedBox(height: 12),
        child,
      ]),
    );
  }
}

// -- Recent quizzes list -------------------------------------------------------

class _RecentQuizzesList extends StatefulWidget {
  final List<Map<String, dynamic>> quizzes;
  final WidgetRef ref;
  final void Function(Map<String, dynamic>)? onEdit;
  final void Function(Map<String, dynamic>)? onDelete;
  const _RecentQuizzesList({required this.quizzes, required this.ref, this.onEdit, this.onDelete});

  @override
  State<_RecentQuizzesList> createState() => _RecentQuizzesListState();
}

class _RecentQuizzesListState extends State<_RecentQuizzesList> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.72, initialPage: 0);
    _ctrl.addListener(() {
      final p = _ctrl.page?.round() ?? 0;
      if (p != _current) setState(() => _current = p);
    });
  }

  @override
  void didUpdateWidget(covariant _RecentQuizzesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_current >= widget.quizzes.length && widget.quizzes.isNotEmpty) {
      _current = widget.quizzes.length - 1;
    } else if (widget.quizzes.isEmpty) {
      _current = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(
        height: 204,
        child: PageView.builder(
          controller: _ctrl,
          itemCount: widget.quizzes.length,
          itemBuilder: (_, i) {
            final q = widget.quizzes[i];
            final published = q['published_at'] != null;
            final dateStr = postDate(
              (published ? q['published_at'] : q['created_at']) as String?,
            );
            final isActive = i == _current;

            return AnimatedScale(
              scale: isActive ? 1.0 : 0.88,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOut,
              child: AnimatedOpacity(
                opacity: isActive ? 1.0 : 0.55,
                duration: const Duration(milliseconds: 280),
                child: GestureDetector(
                  onTap: () {
                    if (!isActive) {
                      _ctrl.animateToPage(i,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut);
                    } else {
                      context.push('/teacher/quizzes/${q['id']}/edit');
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: isActive ? AppTheme.elevatedShadow : AppTheme.softShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        CoverVisual(
                          imageUrl: q['cover_image'] as String?,
                          height: 82,
                          gradient: published ? CoverGradients.quiz : CoverGradients.expired,
                          fallbackIcon: Icons.quiz_rounded,
                          topLeft: published
                              ? null
                              : const CoverBadge(
                                  label: 'Draft',
                                  backgroundColor: Color(0xFF64748B),
                                  textColor: Colors.white,
                                ),
                          topRight: isActive && (widget.onEdit != null || widget.onDelete != null)
                              ? CardMenuPill(
                                  onEdit: widget.onEdit != null ? () => widget.onEdit!(q) : null,
                                  onDelete: widget.onDelete != null ? () => widget.onDelete!(q) : null,
                                )
                              : (isActive && i == 0
                                  ? const CoverBadge(label: 'Latest')
                                  : null),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(q['title'] ?? '',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.primaryDark),
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 3),
                              Text(
                                (q['description'] as String? ?? '').isNotEmpty
                                    ? q['description'] as String
                                    : q['class_name'] ?? q['className'] ?? '',
                                style: const TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
                                maxLines: 2, overflow: TextOverflow.ellipsis,
                              ),
                              const Spacer(),
                              Row(children: [
                                const Icon(Icons.access_time_rounded, size: 11, color: AppTheme.mutedForeground),
                                const SizedBox(width: 4),
                                Expanded(child: Text(dateStr,
                                    style: const TextStyle(fontSize: 10, color: AppTheme.mutedForeground),
                                    maxLines: 1, overflow: TextOverflow.ellipsis)),
                              ]),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      if (widget.quizzes.length > 1) ...[
        const SizedBox(height: 8),
        _DotIndicator(count: widget.quizzes.length, current: _current,
            activeColor: AppTheme.accentQuiz),
      ],
    ]);
  }
}

// -- Recent announcements list — carousel --------------------------------------

class _RecentAnnouncementsList extends StatefulWidget {
  final List<Map<String, dynamic>> announcements;
  final void Function(Map<String, dynamic>)? onEdit;
  final void Function(Map<String, dynamic>)? onDelete;
  const _RecentAnnouncementsList({required this.announcements, this.onEdit, this.onDelete});

  @override
  State<_RecentAnnouncementsList> createState() => _RecentAnnouncementsListState();
}

class _RecentAnnouncementsListState extends State<_RecentAnnouncementsList> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.72, initialPage: 0);
    _ctrl.addListener(() {
      final p = _ctrl.page?.round() ?? 0;
      if (p != _current) setState(() => _current = p);
    });
  }

  @override
  void didUpdateWidget(covariant _RecentAnnouncementsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_current >= widget.announcements.length && widget.announcements.isNotEmpty) {
      _current = widget.announcements.length - 1;
    } else if (widget.announcements.isEmpty) {
      _current = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(
        height: 148,
        child: PageView.builder(
          controller: _ctrl,
          itemCount: widget.announcements.length,
          itemBuilder: (_, i) {
            final a = widget.announcements[i];
            final dateStr = postDate(a['created_at'] as String?);
            final isActive = i == _current;

            return AnimatedScale(
              scale: isActive ? 1.0 : 0.88,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOut,
              child: AnimatedOpacity(
                opacity: isActive ? 1.0 : 0.55,
                duration: const Duration(milliseconds: 280),
                child: GestureDetector(
                  onTap: () {
                    if (!isActive) {
                      _ctrl.animateToPage(i,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut);
                    } else {
                      context.push('/announcements/${a['id']}');
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: isActive ? AppTheme.elevatedShadow : AppTheme.softShadow,
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          width: 32, height: 32,
                          decoration: BoxDecoration(
                            color: AppTheme.accentAnnounce.withAlpha(22),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.campaign_rounded, color: AppTheme.accentAnnounce, size: 16),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            a['className'] ?? '',
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryDark),
                            maxLines: 1, overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (isActive && i == 0)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.accentAnnounce.withAlpha(22),
                              borderRadius: BorderRadius.circular(50),
                            ),
                            child: Text('Latest',
                                style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppTheme.accentAnnounce)),
                          ),
                        if (isActive && (widget.onEdit != null || widget.onDelete != null)) ...[
                          const SizedBox(width: 2),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {},
                            child: PopupMenuButton<String>(
                              padding: EdgeInsets.zero,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              itemBuilder: (_) => [
                                if (widget.onEdit != null)
                                  const PopupMenuItem(value: 'edit', child: Row(children: [
                                    Icon(Icons.edit_outlined, size: 16, color: AppTheme.primaryDark),
                                    SizedBox(width: 8), Text('Edit'),
                                  ])),
                                if (widget.onDelete != null)
                                  const PopupMenuItem(value: 'delete', child: Row(children: [
                                    Icon(Icons.delete_outline_rounded, size: 16, color: AppTheme.destructive),
                                    SizedBox(width: 8), Text('Delete', style: TextStyle(color: AppTheme.destructive)),
                                  ])),
                              ],
                              onSelected: (v) {
                                if (v == 'edit') widget.onEdit?.call(a);
                                if (v == 'delete') widget.onDelete?.call(a);
                              },
                              child: const SizedBox(
                                width: 28,
                                height: 28,
                                child: Center(
                                  child: Icon(Icons.more_horiz_rounded, size: 18, color: AppTheme.mutedForeground),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ]),
                      const SizedBox(height: 8),
                      if ((a['title'] as String? ?? '').isNotEmpty) ...[
                        Text(
                          a['title'] as String,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.primaryDark, height: 1.3),
                          maxLines: 1, overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                      ],
                      Expanded(
                        child: Text(
                          a['body'] ?? '',
                          style: const TextStyle(fontSize: 12, color: AppTheme.mutedForeground, height: 1.4),
                          maxLines: isActive ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (dateStr.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(dateStr, style: const TextStyle(fontSize: 10, color: AppTheme.mutedForeground)),
                      ],
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      if (widget.announcements.length > 1) ...[
        const SizedBox(height: 8),
        _DotIndicator(count: widget.announcements.length, current: _current,
            activeColor: AppTheme.accentAnnounce),
      ],
    ]);
  }
}

// -- Recent lessons list — carousel -------------------------------------------

class _RecentLessonsList extends StatefulWidget {
  final List<Map<String, dynamic>> lessons;
  final void Function(Map<String, dynamic>)? onEdit;
  final void Function(Map<String, dynamic>)? onDelete;
  const _RecentLessonsList({required this.lessons, this.onEdit, this.onDelete});

  @override
  State<_RecentLessonsList> createState() => _RecentLessonsListState();
}

class _RecentLessonsListState extends State<_RecentLessonsList> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.72, initialPage: 0);
    _ctrl.addListener(() {
      final p = _ctrl.page?.round() ?? 0;
      if (p != _current) setState(() => _current = p);
    });
  }

  @override
  void didUpdateWidget(covariant _RecentLessonsList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_current >= widget.lessons.length && widget.lessons.isNotEmpty) {
      _current = widget.lessons.length - 1;
    } else if (widget.lessons.isEmpty) {
      _current = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(
        height: 204,
        child: PageView.builder(
          controller: _ctrl,
          itemCount: widget.lessons.length,
          itemBuilder: (_, i) {
            final l = widget.lessons[i];
            final published = l['published'] as bool? ?? false;
            final dateStr = postDate(
              (published ? l['published_at'] : l['created_at']) as String?,
            );
            final isActive = i == _current;

            return AnimatedScale(
              scale: isActive ? 1.0 : 0.88,
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOut,
              child: AnimatedOpacity(
                opacity: isActive ? 1.0 : 0.55,
                duration: const Duration(milliseconds: 280),
                child: GestureDetector(
                  onTap: () {
                    if (!isActive) {
                      _ctrl.animateToPage(i,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOut);
                    } else {
                      widget.onEdit?.call(l);
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: isActive ? AppTheme.elevatedShadow : AppTheme.softShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        CoverVisual(
                          imageUrl: l['cover_image'] as String?,
                          height: 82,
                          gradient: published ? CoverGradients.lesson : CoverGradients.expired,
                          fallbackIcon: Icons.menu_book_rounded,
                          topLeft: published
                              ? null
                              : const CoverBadge(
                                  label: 'Draft',
                                  backgroundColor: Color(0xFF64748B),
                                  textColor: Colors.white,
                                ),
                          topRight: isActive && (widget.onEdit != null || widget.onDelete != null)
                              ? CardMenuPill(
                                  onEdit: widget.onEdit != null ? () => widget.onEdit!(l) : null,
                                  onDelete: widget.onDelete != null ? () => widget.onDelete!(l) : null,
                                )
                              : (isActive && i == 0
                                  ? const CoverBadge(label: 'Latest')
                                  : null),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(l['title'] ?? '',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.primaryDark),
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              const SizedBox(height: 3),
                              Text(
                                (l['description'] as String? ?? '').isNotEmpty
                                    ? l['description'] as String
                                    : (l['audience_label'] as String? ?? l['className'] as String? ?? 'All Classes'),
                                style: const TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
                                maxLines: 2, overflow: TextOverflow.ellipsis,
                              ),
                              const Spacer(),
                              Row(children: [
                                const Icon(Icons.access_time_rounded, size: 11, color: AppTheme.mutedForeground),
                                const SizedBox(width: 4),
                                Expanded(child: Text(dateStr,
                                    style: const TextStyle(fontSize: 10, color: AppTheme.mutedForeground),
                                    maxLines: 1, overflow: TextOverflow.ellipsis)),
                              ]),
                            ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      if (widget.lessons.length > 1) ...[
        const SizedBox(height: 8),
        _DotIndicator(count: widget.lessons.length, current: _current,
            activeColor: AppTheme.accentGrammar),
      ],
    ]);
  }
}

// -- See all button ------------------------------------------------------------

class _SeeAllBtn extends StatelessWidget {
  final VoidCallback onTap;
  const _SeeAllBtn({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.secondary,
          borderRadius: BorderRadius.circular(50),
        ),
        child: const Text(
          'See all',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: AppTheme.primaryDark),
        ),
      ),
    );
  }
}

// -- Class card ----------------------------------------------------------------

class _ClassCard extends ConsumerWidget {
  final dynamic cls;
  const _ClassCard({required this.cls});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = cls['name']?.toString() ?? '';
    final code = cls['class_code']?.toString() ?? '';
    final classId = cls['id']?.toString() ?? '';
    final studentCount = cls['student_count'] ?? 0;

    final activeChallenges =
        ref.watch(activeChallengesProvider).whenOrNull(data: (d) => d) ?? [];
    final classChallenge = activeChallenges
        .where((c) => c['class_id']?.toString() == classId)
        .firstOrNull;
    final isLive = classChallenge?['status'] == 'active';

    return ArticleCard(
      onTap: () => context.push('/teacher/classes/$classId'),
      coverImageUrl: cls['cover_image'] as String?,
      coverGradient: CoverGradients.forClass(name),
      fallbackIcon: Icons.school_rounded,
      coverHeight: 110,
      coverTopLeft: CoverBadge(
        label: '$studentCount student${studentCount == 1 ? '' : 's'}',
        icon: Icons.people_outline_rounded,
      ),
      coverTopRight: code.isNotEmpty
          ? CoverBadge(
              label: code,
              icon: Icons.vpn_key_outlined,
            )
          : null,
      title: name,
      footerLeft: classChallenge != null
          ? ClassChallengePill(
              isLive: isLive,
              quizTitle: classChallenge['quiz_title'] as String? ?? 'Challenge',
            )
          : const Text(
              'Manage lessons, quizzes & announcements',
              style: TextStyle(fontSize: 12, color: AppTheme.mutedForeground),
            ),
      footerRight: const Icon(
        Icons.arrow_forward_rounded,
        size: 18,
        color: AppTheme.primary,
      ),
    );
  }
}

// -- Header icon button (glass) ------------------------------------------------

// ignore: unused_element
class _HeaderIconBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  const _HeaderIconBtn({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 40,
        height: 40,
        margin: const EdgeInsets.only(left: 6),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(28),
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: Colors.white.withAlpha(50)),
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}

// -- Dot indicator -------------------------------------------------------------

class _DotIndicator extends StatelessWidget {
  final int count;
  final int current;
  final Color activeColor;

  const _DotIndicator({
    required this.count,
    required this.current,
    required this.activeColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(count, (i) {
        final isActive = i == current;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          width: isActive ? 18 : 6,
          height: 6,
          decoration: BoxDecoration(
            color: isActive ? activeColor : AppTheme.mutedForeground.withAlpha(60),
            borderRadius: BorderRadius.circular(50),
          ),
        );
      }),
    );
  }
}

// -- Badge icon button (bell count badge + dot badge) -------------------------

class _BadgeIconButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final int badgeCount;      // shows number badge when > 0
  final bool hasDot;         // shows a plain dot when true
  final Color dotColor;
  final VoidCallback onPressed;

  const _BadgeIconButton({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.badgeCount = 0,
    this.hasDot = false,
    this.dotColor = const Color(0xFFFF5252),
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        IconButton(
          icon: Icon(icon, color: Colors.white),
          tooltip: tooltip,
          splashRadius: 20,
          onPressed: onPressed,
        ),
        if (badgeCount > 0)
          Positioned(
            top: 6,
            right: 4,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: dotColor,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
                constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                child: Text(
                  badgeCount > 99 ? '99+' : '$badgeCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    height: 1.2,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          )
        else if (hasDot)
          Positioned(
            top: 8,
            right: 6,
            child: IgnorePointer(
              child: Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

