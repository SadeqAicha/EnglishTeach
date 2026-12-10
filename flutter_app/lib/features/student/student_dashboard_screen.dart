import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/active_challenge_banner.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';
import '../../core/providers/badge_providers.dart';
import '../shared/quiz_detail_screen.dart';

// ── Providers ────────────────────────────────────────────────────────────────

final studentClassesProvider = FutureProvider<List<dynamic>>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final resp = await ref.read(dioProvider).get('/enrollments/my-classes/');
  return resp.data as List<dynamic>;
});

final studentHomeProvider = FutureProvider<_StudentHomeData>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final classes = await ref.watch(studentClassesProvider.future);
  if (classes.isEmpty) {
    return _StudentHomeData(
      classes: [],
      recentQuizzes: [],
      recentAnnouncements: [],
      recentLessons: [],
    );
  }

  final dio = ref.read(dioProvider);
  final results = await Future.wait([
    dio.get('/quizzes/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
    dio.get('/announcements/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
    dio.get('/lessons/').then((r) => r.data as List).catchError((_) => <dynamic>[]),
  ]);

  final quizzes = results[0]
      .map((q) => Map<String, dynamic>.from(q as Map))
      .toList();
  final announcements = results[1]
      .map((a) => Map<String, dynamic>.from(a as Map))
      .toList();
  final lessons = results[2]
      .map((l) => Map<String, dynamic>.from(l as Map))
      .toList();

  quizzes.sort((a, b) => (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));
  announcements.sort((a, b) => (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));
  lessons.sort((a, b) => (b['created_at'] ?? '').compareTo(a['created_at'] ?? ''));

  return _StudentHomeData(
    classes: classes,
    recentQuizzes: quizzes.take(6).toList(),
    recentAnnouncements: announcements.take(6).toList(),
    recentLessons: lessons.take(6).toList(),
  );
});

class _StudentHomeData {
  final List<dynamic> classes;
  final List<Map<String, dynamic>> recentQuizzes;
  final List<Map<String, dynamic>> recentAnnouncements;
  final List<Map<String, dynamic>> recentLessons;
  _StudentHomeData({
    required this.classes,
    required this.recentQuizzes,
    required this.recentAnnouncements,
    required this.recentLessons,
  });
}

String _resolveStudentLessonClassId(
    Map<String, dynamic> lesson, List<dynamic> classes) {
  final direct = lesson['target_class']?.toString() ?? '';
  if (direct.isNotEmpty) return direct;
  final label = lesson['audience_label'] as String? ?? '';
  for (final c in classes) {
    if (c is Map && (c['class_name']?.toString() ?? '') == label) {
      return c['class_id']?.toString() ?? '';
    }
  }
  if (classes.isNotEmpty && classes.first is Map) {
    return (classes.first as Map)['class_id']?.toString() ?? '';
  }
  return '';
}

// ── Screen ────────────────────────────────────────────────────────────────────

class StudentDashboardScreen extends ConsumerWidget {
  const StudentDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classesAsync = ref.watch(studentClassesProvider);
    final homeAsync = ref.watch(studentHomeProvider);

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(studentClassesProvider);
          ref.invalidate(studentHomeProvider);
        },
        child: CustomScrollView(
          slivers: [
            // ── Blue header (same as teacher dashboard) ────────────────────
            SliverToBoxAdapter(child: _buildHeader(context, ref, classesAsync)),

            // ── Classes section ────────────────────────────────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                child: Row(children: [
                  const Icon(Icons.class_rounded,
                      color: AppTheme.primaryDark, size: 20),
                  const SizedBox(width: 8),
                  const Text('My Classes',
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
                      onRetry: () => ref.invalidate(studentClassesProvider))),
              data: (classes) => classes.isEmpty
                  ? SliverToBoxAdapter(child: _emptyClasses(context, ref))
                  : SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      sliver: SliverList.separated(
                        itemCount: classes.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (ctx, i) => _StudentClassCard(cls: classes[i]),
                      ),
                    ),
            ),

            // ── Recent announcements ───────────────────────────────────────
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
                        trailing: _SeeAllBtn(
                            onTap: () => context.go('/student/lessons')),
                        child: _StudentAnnouncementsCarousel(
                          announcements: d.recentAnnouncements,
                        ),
                      ),
              ),
            ),

            // ── Recent lessons ─────────────────────────────────────────────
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
                        trailing: _SeeAllBtn(
                            onTap: () => context.go('/student/lessons')),
                        child: _StudentLessonsCarousel(
                          lessons: d.recentLessons,
                          onOpen: (l) {
                            final classId =
                                _resolveStudentLessonClassId(l, d.classes);
                            if (classId.isEmpty) return;
                            context.push(
                                '/student/classes/$classId/lessons/${l['id']}');
                          },
                        ),
                      ),
              ),
            ),

            // ── Recent quizzes ─────────────────────────────────────────────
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
                        trailing: _SeeAllBtn(
                            onTap: () => context.go('/student/lessons')),
                        child: _StudentQuizzesCarousel(quizzes: d.recentQuizzes),
                      ),
              ),
            ),

            const SliverToBoxAdapter(child: SizedBox(height: 100)),
          ],
        ),
      ),
      floatingActionButton: Container(
        decoration: BoxDecoration(
          gradient: AppTheme.headerGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.glowShadow,
        ),
        child: FloatingActionButton.extended(
          onPressed: () => _showJoinDialog(context, ref),
          backgroundColor: Colors.transparent,
          elevation: 0,
          icon: const Icon(Icons.add, color: Colors.white),
          label: const Text('Join Class',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }

  Widget _buildHeader(
      BuildContext context, WidgetRef ref, AsyncValue<List<dynamic>> classesAsync) {
    final topPad = MediaQuery.of(context).padding.top;
    final classCount = classesAsync.whenOrNull(data: (d) => d.length) ?? 0;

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
              Text('My Learning',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.4)),
              SizedBox(height: 2),
              Text('Classes, quizzes & lessons',
                  style: TextStyle(color: Colors.white70, fontSize: 13)),
            ]),
          ),
          Consumer(builder: (context, ref, _) {
            final hasChallenge = ref
                .watch(activeChallengeProvider)
                .whenOrNull(data: (c) => c != null) ?? false;
            return _BadgeIconButton(
              icon: Icons.bolt_rounded,
              tooltip: 'Live Challenges',
              hasDot: hasChallenge,
              dotColor: const Color(0xFFFF5252),
              onPressed: () => context.push('/student/challenges'),
            );
          }),
          Consumer(builder: (context, ref, _) {
            final cnt = ref
                .watch(unreadNotifCountProvider)
                .whenOrNull(data: (n) => n) ?? 0;
            return _BadgeIconButton(
              icon: Icons.notifications_outlined,
              tooltip: 'Notifications',
              badgeCount: cnt,
              onPressed: () => context.push('/notifications'),
            );
          }),
        ]),
        if (classCount > 0) ...[
          const SizedBox(height: 14),
          Row(children: [
            GlassChip(
              label: '$classCount class${classCount > 1 ? "es" : ""}',
              icon: Icons.class_rounded,
            ),
          ]),
        ],
      ]),
    );
  }

  Widget _emptyClasses(BuildContext context, WidgetRef ref) {
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(children: [
        const Icon(Icons.school_outlined, size: 40, color: AppTheme.primary),
        const SizedBox(height: 10),
        const Text('No classes yet',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 15,
                color: AppTheme.primaryDark)),
        const SizedBox(height: 4),
        const Text('Join a class with a code to start learning!',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.mutedForeground, fontSize: 12)),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: () => _showJoinDialog(context, ref),
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Join Class'),
        ),
      ]),
    );
  }

  Future<void> _showJoinDialog(BuildContext context, WidgetRef ref) async {
    final ctrl = TextEditingController();
    String? error;
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
          title: const Text('Join a Class',
              style: TextStyle(
                  fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (error != null)
              Container(
                  padding: const EdgeInsets.all(10),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                      color: AppTheme.destructiveSoft,
                      borderRadius: BorderRadius.circular(12)),
                  child: Text(error!,
                      style: const TextStyle(color: AppTheme.destructive))),
            TextField(
              controller: ctrl,
              decoration: const InputDecoration(
                labelText: 'Class Code (6 characters)',
                prefixIcon: Icon(Icons.vpn_key_outlined),
                hintText: 'ABC123',
              ),
              textCapitalization: TextCapitalization.characters,
              maxLength: 8,
              onChanged: (val) {
                final pos = ctrl.selection;
                ctrl.value = ctrl.value.copyWith(
                  text: val.toUpperCase(),
                  selection: pos,
                );
              },
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final code = ctrl.text.trim().toUpperCase();
                if (!RegExp(r'^[A-Z0-9]{6}$').hasMatch(code)) {
                  setS(() => error = 'Code must be 6 alphanumeric characters');
                  return;
                }
                try {
                  await ref
                      .read(dioProvider)
                      .post('/enrollments/join/', data: {'class_code': code});
                  triggerContentRefresh(ref);
                  if (ctx.mounted) Navigator.pop(ctx);
                } on DioException catch (e) {
                  setS(() => error = e.response?.data?['class_code']?.first ??
                      e.response?.data?['detail'] ??
                      'Failed to join class');
                }
              },
              child: const Text('Join'),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Class card ────────────────────────────────────────────────────────────────

class _StudentClassCard extends ConsumerWidget {
  final dynamic cls;
  const _StudentClassCard({required this.cls});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final className = cls['class_name'] as String? ?? '';
    final teacherName = cls['teacher_display_name'] as String? ?? '';
    final classId = cls['class_id']?.toString() ?? '';

    final activeChallenges =
        ref.watch(activeChallengesProvider).whenOrNull(data: (d) => d) ?? [];
    final classChallenge = activeChallenges
        .where((c) => c['class_id']?.toString() == classId)
        .firstOrNull;
    final isLive = classChallenge?['status'] == 'active';

    return ArticleCard(
      onTap: () => context.push('/student/classes/$classId'),
      coverImageUrl: cls['cover_image'] as String?,
      coverGradient: CoverGradients.forClass(className),
      fallbackIcon: Icons.school_rounded,
      coverHeight: 112,
      coverTopLeft: const CoverBadge(
        label: 'Class',
        icon: Icons.school_rounded,
      ),
      coverTopRight: classChallenge != null
          ? CoverBadge(
              label: isLive ? 'LIVE' : 'SOON',
              icon: isLive ? Icons.bolt_rounded : Icons.hourglass_top_rounded,
              backgroundColor:
                  isLive ? const Color(0xFFEF4444) : const Color(0xFF6366F1),
              textColor: Colors.white,
            )
          : null,
      eyebrow: 'Teacher: $teacherName',
      eyebrowIcon: Icons.person_outline_rounded,
      eyebrowColor: AppTheme.primary,
      title: className,
      footerLeft: classChallenge != null
          ? ClassChallengePill(
              isLive: isLive,
              quizTitle: classChallenge['quiz_title'] as String? ?? 'Challenge',
            )
          : const Text(
              'Open class feed, lessons & quizzes',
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

// ── Section block ─────────────────────────────────────────────────────────────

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
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 10),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color.withAlpha(22),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(width: 8),
          Text(title,
              style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark)),
          const Spacer(),
          if (trailing != null) trailing!,
        ]),
      ),
      child,
    ]);
  }
}

class _SeeAllBtn extends StatelessWidget {
  final VoidCallback onTap;
  const _SeeAllBtn({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.primary.withAlpha(18),
          borderRadius: BorderRadius.circular(50),
        ),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Text('See all',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primary)),
          SizedBox(width: 2),
          Icon(Icons.arrow_forward_ios_rounded, size: 11, color: AppTheme.primary),
        ]),
      ),
    );
  }
}

// ── Announcements Carousel ────────────────────────────────────────────────────

class _StudentAnnouncementsCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> announcements;
  const _StudentAnnouncementsCarousel({required this.announcements});

  @override
  State<_StudentAnnouncementsCarousel> createState() =>
      _StudentAnnouncementsCarouselState();
}

class _StudentAnnouncementsCarouselState
    extends State<_StudentAnnouncementsCarousel> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.84)
      ..addListener(() {
        final p = _ctrl.page?.round() ?? 0;
        if (p != _current && mounted) setState(() => _current = p);
      });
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
            final dateStr = _postDate(a['created_at'] as String?);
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
                      boxShadow:
                          isActive ? AppTheme.elevatedShadow : AppTheme.softShadow,
                    ),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: AppTheme.accentAnnounce.withAlpha(22),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(Icons.campaign_rounded,
                                  color: AppTheme.accentAnnounce, size: 16),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Announcement',
                                style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryDark),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (isActive && i == 0)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppTheme.accentAnnounce.withAlpha(22),
                                  borderRadius: BorderRadius.circular(50),
                                ),
                                child: const Text('Latest',
                                    style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.accentAnnounce)),
                              ),
                          ]),
                          const SizedBox(height: 8),
                          if ((a['title'] as String? ?? '').isNotEmpty) ...[
                            Text(
                              a['title'] as String,
                              style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primaryDark,
                                  height: 1.3),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                          ],
                          Expanded(
                            child: Text(
                              a['body'] ?? '',
                              style: const TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.mutedForeground,
                                  height: 1.4),
                              maxLines: isActive ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (dateStr.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(dateStr,
                                style: const TextStyle(
                                    fontSize: 10, color: AppTheme.mutedForeground)),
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
        _DotIndicator(
            count: widget.announcements.length,
            current: _current,
            activeColor: AppTheme.accentAnnounce),
      ],
    ]);
  }
}

// ── Lessons Carousel ──────────────────────────────────────────────────────────

class _StudentLessonsCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> lessons;
  final void Function(Map<String, dynamic>) onOpen;
  const _StudentLessonsCarousel({required this.lessons, required this.onOpen});

  @override
  State<_StudentLessonsCarousel> createState() => _StudentLessonsCarouselState();
}

class _StudentLessonsCarouselState extends State<_StudentLessonsCarousel> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.84)
      ..addListener(() {
        final p = _ctrl.page?.round() ?? 0;
        if (p != _current && mounted) setState(() => _current = p);
      });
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
            final dateStr = _postDate(
                (l['published_at'] ?? l['created_at']) as String?);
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
                      widget.onOpen(l);
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow:
                          isActive ? AppTheme.elevatedShadow : AppTheme.softShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CoverVisual(
                              imageUrl: l['cover_image'] as String?,
                              height: 82,
                              gradient: CoverGradients.lesson,
                              fallbackIcon: Icons.menu_book_rounded,
                              topRight: (isActive && i == 0)
                                  ? const CoverBadge(label: 'Latest')
                                  : null,
                            ),
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 10, 14, 10),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(l['title'] ?? '',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: AppTheme.primaryDark),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 3),
                                      Text(
                                        (l['description'] as String? ?? '')
                                                .isNotEmpty
                                            ? l['description'] as String
                                            : (l['audience_label'] as String? ??
                                                'Lesson'),
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.mutedForeground),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const Spacer(),
                                      Row(children: [
                                        if (dateStr.isNotEmpty)
                                          Text(dateStr,
                                              style: const TextStyle(
                                                  fontSize: 10,
                                                  color:
                                                      AppTheme.mutedForeground)),
                                        const Spacer(),
                                        const Text('Read lesson →',
                                            style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                                color: AppTheme.accentGrammar)),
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
        _DotIndicator(
            count: widget.lessons.length,
            current: _current,
            activeColor: AppTheme.accentGrammar),
      ],
    ]);
  }
}

// ── Quizzes Carousel ──────────────────────────────────────────────────────────

class _StudentQuizzesCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> quizzes;
  const _StudentQuizzesCarousel({required this.quizzes});

  @override
  State<_StudentQuizzesCarousel> createState() => _StudentQuizzesCarouselState();
}

class _StudentQuizzesCarouselState extends State<_StudentQuizzesCarousel> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.84)
      ..addListener(() {
        final p = _ctrl.page?.round() ?? 0;
        if (p != _current && mounted) setState(() => _current = p);
      });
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
            final mySub = q['my_submission'] as Map<String, dynamic>?;
            final isDone = mySub != null;
            final myScore = (mySub?['score'] as num?)?.toDouble();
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
                      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => QuizDetailScreen(quizId: q['id'] as String, isTeacher: false)));
                    }
                  },
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow:
                          isActive ? AppTheme.elevatedShadow : AppTheme.softShadow,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CoverVisual(
                              imageUrl: q['cover_image'] as String?,
                              height: 82,
                              gradient: CoverGradients.quiz,
                              fallbackIcon: Icons.quiz_rounded,
                              topLeft: isDone
                                  ? CoverBadge(
                                      label: myScore != null
                                          ? 'Done · ${myScore.toStringAsFixed(0)}%'
                                          : 'Completed',
                                      icon: Icons.check_circle_rounded,
                                      backgroundColor: AppTheme.successSoft,
                                      textColor: AppTheme.scoreHigh,
                                    )
                                  : null,
                              topRight: (q['level'] as String? ?? '').isNotEmpty
                                  ? CoverBadge(label: q['level'] as String)
                                  : null,
                            ),
                            Expanded(
                              child: Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 10, 14, 10),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(q['title'] ?? '',
                                          style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 14,
                                              color: AppTheme.primaryDark),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis),
                                      const SizedBox(height: 3),
                                      Text(
                                        (q['topic'] as String? ?? '').isNotEmpty
                                            ? q['topic'] as String
                                            : (q['class_name'] as String? ??
                                                'Quiz'),
                                        style: const TextStyle(
                                            fontSize: 11,
                                            color: AppTheme.mutedForeground),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const Spacer(),
                                      Row(children: [
                                        Text(
                                          q['class_name'] as String? ?? '',
                                          style: const TextStyle(
                                              fontSize: 10,
                                              color: AppTheme.mutedForeground),
                                        ),
                                        const Spacer(),
                                        Text(
                                          isDone ? 'View result →' : 'Open quiz →',
                                          style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: isDone
                                                  ? AppTheme.scoreHigh
                                                  : AppTheme.accentQuiz),
                                        ),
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
        _DotIndicator(
            count: widget.quizzes.length,
            current: _current,
            activeColor: AppTheme.accentQuiz),
      ],
    ]);
  }
}

// ── Shared helpers ────────────────────────────────────────────────────────────

String _postDate(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  try {
    final dt = DateTime.parse(iso).toLocal();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}';
  } catch (_) {
    return '';
  }
}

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
        final active = i == current;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: active ? 18 : 6,
          height: 6,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(
            color: active ? activeColor : AppTheme.border,
            borderRadius: BorderRadius.circular(3),
          ),
        );
      }),
    );
  }
}

// ── Badge icon button (shared with teacher dashboard) ─────────────────────────

class _BadgeIconButton extends StatelessWidget {
  final IconData icon;
  final String? tooltip;
  final int badgeCount;
  final bool hasDot;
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
