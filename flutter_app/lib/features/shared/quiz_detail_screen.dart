import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';
import '../../core/cache/app_cache.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/comments_section.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Quiz Detail Screen — modern rich design
// ─────────────────────────────────────────────────────────────────────────────

class QuizDetailScreen extends ConsumerStatefulWidget {
  final String quizId;
  final bool isTeacher;
  const QuizDetailScreen({super.key, required this.quizId, required this.isTeacher});

  @override
  ConsumerState<QuizDetailScreen> createState() => _QuizDetailScreenState();
}

class _QuizDetailScreenState extends ConsumerState<QuizDetailScreen>
    with SingleTickerProviderStateMixin {
  Map<String, dynamic>? _quiz;
  bool _loading = true;
  String? _error;
  late AnimationController _animCtrl;
  late Animation<double> _fadeAnim;

  String get _cacheKey => 'quiz_detail_${widget.quizId}';

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
    _fadeAnim = CurvedAnimation(parent: _animCtrl, curve: Curves.easeOut);
    final cached = AppCache.get<Map<String, dynamic>>(_cacheKey);
    if (cached != null) {
      _quiz = cached;
      _loading = false;
      _animCtrl.value = 1.0;
      _load(silent: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _quiz == null) {
      setState(() { _loading = true; _error = null; });
    }
    try {
      final resp = await ref.read(dioProvider).get('/quizzes/${widget.quizId}/');
      final data = resp.data as Map<String, dynamic>;
      AppCache.set(_cacheKey, data);
      if (!mounted) return;
      final wasNull = _quiz == null;
      setState(() { _quiz = data; _loading = false; _error = null; });
      if (wasNull) _animCtrl.forward(from: 0);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_quiz == null) _error = 'Could not load quiz.';
      });
    }
  }

  Future<void> _launchChallengeFromQuiz() async {
    final quiz = _quiz;
    if (quiz == null) return;
    String classId = quiz['class_id']?.toString() ?? '';
    String className = quiz['class_name']?.toString() ?? '';
    int studentCount = (quiz['student_count'] as num?)?.toInt() ?? 0;

    List<Map<String, dynamic>> teacherClasses = [];
    if (classId.isEmpty) {
      try {
        final resp = await ref.read(dioProvider).get('/classes/');
        final allClasses = (resp.data as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        final audIds = ((quiz['audience_ids'] as List?) ?? [])
            .map((e) => e.toString())
            .toSet();
        teacherClasses = (quiz['audience_all'] == true || audIds.isEmpty)
            ? allClasses
            : allClasses
                .where((c) => audIds.contains(c['id'].toString()))
                .toList();
      } catch (_) {}
      if (!mounted) return;
      if (teacherClasses.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Create a class first before launching a challenge.'),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }
      classId = teacherClasses.first['id'].toString();
      className = teacherClasses.first['name'] as String? ?? 'Class';
      studentCount = (teacherClasses.first['student_count'] as num?)?.toInt() ?? 0;
    }

    int duration = 10;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
          title: const Row(children: [
            Icon(Icons.bolt_rounded, color: Color(0xFFF59E0B)),
            SizedBox(width: 8),
            Expanded(child: Text('Launch Live Challenge')),
          ]),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Start a real-time challenge for "${quiz['title']}"?',
                style: const TextStyle(color: AppTheme.primaryDark),
              ),
              if (teacherClasses.isNotEmpty) ...[
                const SizedBox(height: 14),
                AppDropdown<String>(
                  label: 'Target Class',
                  sheetTitle: 'Select Target Class',
                  value: classId,
                  prefixIcon: Icons.class_rounded,
                  items: teacherClasses.map((c) {
                    final id = c['id'].toString();
                    final name = c['name'] as String? ?? '';
                    final count = (c['student_count'] as num?)?.toInt() ?? 0;
                    return AppDropdownItem<String>(
                      value: id,
                      label: name,
                      subtitle: '$count student${count == 1 ? '' : 's'}',
                      icon: Icons.school_rounded,
                    );
                  }).toList(),
                  onChanged: (val) {
                    final picked = teacherClasses.firstWhere((c) => c['id'].toString() == val);
                    setS(() {
                      classId = val;
                      className = picked['name'] as String? ?? '';
                      studentCount = (picked['student_count'] as num?)?.toInt() ?? 0;
                    });
                  },
                ),
              ],
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: studentCount == 0
                      ? AppTheme.warningBg
                      : const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  Icon(
                    Icons.groups_rounded,
                    size: 18,
                    color: studentCount == 0
                        ? AppTheme.warningForeground
                        : const Color(0xFF1D6FE9),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      studentCount == 0
                          ? '$className has 0 enrolled students.'
                          : '$className · $studentCount student${studentCount == 1 ? '' : 's'} will be notified',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: studentCount == 0
                            ? AppTheme.warningForeground
                            : AppTheme.primaryDark,
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              const Text(
                'Duration',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.mutedForeground,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [3, 5, 10, 15, 20].map((m) {
                  final sel = duration == m;
                  return ChoiceChip(
                    label: Text('${m}m'),
                    selected: sel,
                    onSelected: (_) => setS(() => duration = m),
                  );
                }).toList(),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.bolt_rounded, size: 18),
              label: const Text('Go Live'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      final resp = await ref.read(dioProvider).post('/challenges/', data: {
        'quiz_id':          widget.quizId,
        'class_id':         classId,
        'duration_minutes': duration,
      });
      final challengeId = resp.data['id'].toString();
      if (mounted) {
        context.push('/teacher/challenges/$challengeId/monitor');
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not launch live challenge.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _deleteQuiz() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Quiz'),
        content: const Text('All submissions will be permanently deleted. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref.read(dioProvider).delete('/quizzes/${widget.quizId}/');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Quiz deleted'), backgroundColor: Colors.red),
        );
        context.pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Delete failed'), backgroundColor: Colors.red),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null || _quiz == null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorBanner(message: _error ?? 'Unknown error', onRetry: _load),
      );
    }

    final quiz = _quiz!;
    final questions = (quiz['questions'] as List<dynamic>? ?? []);
    final topMissed = (quiz['top_missed_questions'] as List<dynamic>? ?? []);
    final isPublished = quiz['published_at'] != null;
    final mySub = quiz['my_submission'] as Map<String, dynamic>?;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SingleChildScrollView(
          child: Column(
            children: [
              _buildHeroHeader(quiz, isPublished, questions.length),
              Transform.translate(
                offset: const Offset(0, -26),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Completed card for student (matches mockup)
                      if (!widget.isTeacher && mySub != null) ...[
                        _buildCompletedBanner(mySub, questions.length),
                        const SizedBox(height: 16),
                      ],
                      // Ready card for student who hasn't taken the quiz yet
                      if (!widget.isTeacher && mySub == null) ...[
                        _buildStudentReadyCard(quiz, questions.length),
                        const SizedBox(height: 16),
                      ],
                      // Questions preview (teacher ONLY — never shown to students)
                      if (widget.isTeacher && questions.isNotEmpty) ...[
                        _buildQuestionsPreview(questions),
                        const SizedBox(height: 16),
                      ],
                      // Top 3 most missed questions (teacher ONLY)
                      if (widget.isTeacher && topMissed.isNotEmpty) ...[
                        _buildTopMissedQuestions(topMissed),
                        const SizedBox(height: 16),
                      ],
                      // Comments section
                      CommentsSection(
                        targetType: 'quiz',
                        targetId: widget.quizId,
                        accentColor: AppTheme.accentQuiz,
                        margin: EdgeInsets.zero,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _buildBottomBar(quiz, isPublished, mySub),
    );
  }

  // ── Hero Header ────────────────────────────────────────────────────────────

  Widget _buildHeroHeader(Map<String, dynamic> quiz, bool isPublished, int questionCount) {
    final coverUrl = quiz['cover_image'] as String?;
    final hasCover = coverUrl != null && coverUrl.isNotEmpty;
    final timeLimitSeconds = quiz['time_limit_seconds'] as int?;
    final qType = (quiz['question_type'] as String? ?? '').trim();
    final topPad = MediaQuery.of(context).padding.top;

    return Stack(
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
                        decoration: const BoxDecoration(gradient: AppTheme.headerGradient),
                      ),
                    ),
                  )
                : Container(
                    decoration: const BoxDecoration(gradient: AppTheme.headerGradient),
                    child: CustomPaint(
                      painter: HeaderPatternPainter(),
                      child: const SizedBox.expand(),
                    ),
                  ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(18, topPad + 10, 18, 46),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top bar: back button + type pill (and teacher menu)
                Row(children: [
                  _GlassButton(
                    icon: Icons.arrow_back_rounded,
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (!isPublished) ...[
                    _StatusBadge(isPublished: false),
                    const SizedBox(width: 8),
                  ],
                  if (qType.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(36),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withAlpha(55)),
                      ),
                      child: Text(
                        _shortQuizType(qType),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (widget.isTeacher) ...[
                    const SizedBox(width: 8),
                    _buildTeacherMenu(quiz, isPublished),
                  ],
                ]),
                const SizedBox(height: 22),
                // Title
                Text(
                  quiz['title'] ?? '',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    height: 1.15,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 20),
                // Frosted glass stat cards (questions, time & teacher audience)
                Row(children: [
                  Expanded(
                    child: _HeaderStatBox(
                      value: '$questionCount',
                      label: 'questions',
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _HeaderStatBox(
                      value: timeLimitSeconds != null ? '${timeLimitSeconds}s' : 'No limit',
                      label: 'per question',
                    ),
                  ),
                  if (widget.isTeacher) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: (() {
                        final isAll = quiz['audience_all'] == true ||
                            (quiz['class_name'] as String? ?? '').isEmpty;
                        final audClasses = ((quiz['audience_classes'] as List?) ?? [])
                            .map((e) => Map<String, dynamic>.from(e as Map))
                            .toList();
                        final sc = (quiz['student_count'] as num?)?.toInt() ?? 0;
                        final labelText = '$sc student${sc == 1 ? '' : 's'}';
                        final valueText = isAll
                            ? 'All Classes'
                            : (audClasses.length > 1
                                ? '${audClasses.length} classes ▾'
                                : quiz['class_name'] as String);
                        return GestureDetector(
                          onTap: isAll || audClasses.isEmpty
                              ? null
                              : () {
                                  if (audClasses.length == 1) {
                                    context.push('/teacher/classes/${audClasses.first['id']}');
                                  } else {
                                    _showAudienceClassesSheet(context, audClasses);
                                  }
                                },
                          child: _HeaderStatBox(
                            value: valueText,
                            label: labelText,
                          ),
                        );
                      })(),
                    ),
                  ],
                ]),
              ],
            ),
          ),
        ],
    );
  }

  void _showAudienceClassesSheet(
    BuildContext context,
    List<Map<String, dynamic>> classes,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: EdgeInsets.fromLTRB(
            20, 14, 20, 20 + MediaQuery.of(ctx).padding.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppTheme.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Target Classes (${classes.length})',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryDark,
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(ctx).size.height * 0.45,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: classes.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) {
                  final c = classes[i];
                  final id = c['id'].toString();
                  final name = c['name'] as String? ?? 'Class';
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.push('/teacher/classes/$id');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: Row(children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceAltAccent,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(Icons.class_outlined,
                              color: AppTheme.primary, size: 18),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            name,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryDark,
                            ),
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded,
                            color: AppTheme.mutedForeground),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTeacherMenu(Map<String, dynamic> quiz, bool isPublished) {
    return PopupMenuButton<String>(
      icon: Container(
        width: 36, height: 36,
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: Colors.white24),
        ),
        child: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 18),
      ),
      offset: const Offset(0, 50),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'edit',
          child: Row(children: [
            Icon(Icons.edit_rounded, size: 18, color: AppTheme.primaryDark),
            SizedBox(width: 10), Text('Edit Questions'),
          ]),
        ),
        const PopupMenuItem(
          value: 'preview',
          child: Row(children: [
            Icon(Icons.play_circle_outline_rounded, size: 18, color: AppTheme.accentQuiz),
            SizedBox(width: 10), Text('Preview Quiz'),
          ]),
        ),
        if (isPublished) ...[
          const PopupMenuItem(
            value: 'challenge',
            child: Row(children: [
              Icon(Icons.bolt_rounded, size: 18, color: Color(0xFFF59E0B)),
              SizedBox(width: 10), Text('Launch Live Challenge'),
            ]),
          ),
          const PopupMenuItem(
            value: 'results',
            child: Row(children: [
              Icon(Icons.bar_chart_rounded, size: 18, color: AppTheme.primary),
              SizedBox(width: 10), Text('View Results'),
            ]),
          ),
          const PopupMenuItem(
            value: 'errors',
            child: Row(children: [
              Icon(Icons.analytics_outlined, size: 18, color: Colors.orange),
              SizedBox(width: 10), Text('Error Report'),
            ]),
          ),
        ],
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'delete',
          child: Row(children: [
            Icon(Icons.delete_outline_rounded, size: 18, color: Colors.red),
            SizedBox(width: 10),
            Text('Delete Quiz', style: TextStyle(color: Colors.red)),
          ]),
        ),
      ],
      onSelected: (value) async {
        switch (value) {
          case 'edit':
            await context.push('/teacher/quizzes/${widget.quizId}/edit');
            _load();
          case 'preview':
            context.push('/teacher/quizzes/${widget.quizId}/preview');
          case 'challenge':
            _launchChallengeFromQuiz();
          case 'results':
            context.push('/teacher/quizzes/${widget.quizId}/results');
          case 'errors':
            context.push('/teacher/quizzes/${widget.quizId}/error-report');
          case 'delete':
            _deleteQuiz();
        }
      },
    );
  }

  // ── Completed Card (student, floating on header) ───────────────────────────

  Widget _buildCompletedBanner(Map<String, dynamic> mySub, int totalQuestions) {
    final score = (mySub['score'] as num?)?.toDouble() ?? 0;
    final subId = mySub['id']?.toString() ?? '';
    final Color color = score >= 80
        ? AppTheme.scoreHigh
        : score >= 60
            ? AppTheme.accentSpelling
            : AppTheme.destructive;

    final String feedback;
    if (score >= 80) {
      feedback = 'Great job! You mastered this quiz.';
    } else if (score >= 60) {
      feedback = 'Good effort! Review corrections to aim even higher.';
    } else {
      feedback = 'A little more practice and you will do even better!';
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'QUIZ COMPLETED',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: AppTheme.mutedForeground,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${score.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 36,
                  fontWeight: FontWeight.w900,
                  color: color,
                  height: 1,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'your score',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.mutedForeground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (score / 100).clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: const Color(0xFFEBF0F5),
              color: color,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            feedback,
            style: const TextStyle(
              fontSize: 13.5,
              color: AppTheme.mutedForeground,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: () => context.push(
                '/student/quizzes/${widget.quizId}/result?submissionId=$subId'),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Result details',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primary,
                  ),
                ),
                SizedBox(width: 5),
                Icon(Icons.arrow_forward_rounded,
                    size: 16, color: AppTheme.primary),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudentReadyCard(Map<String, dynamic> quiz, int totalQuestions) {
    final desc = (quiz['description'] as String? ?? '').trim();
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'READY TO START',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
              color: AppTheme.mutedForeground,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            desc.isNotEmpty
                ? desc
                : 'Answer all $totalQuestions questions carefully. Your score will be saved as soon as you submit.',
            style: const TextStyle(
              fontSize: 14,
              color: AppTheme.primaryDark,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  // ── Questions Preview ──────────────────────────────────────────────────────

  Widget _buildQuestionsPreview(List questions) {
    final preview = questions.take(3).toList();
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
            child: Row(children: [
              const Icon(Icons.list_alt_rounded, size: 18, color: AppTheme.primaryDark),
              const SizedBox(width: 8),
              const Text('Questions',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold,
                      color: AppTheme.primaryDark)),
              const Spacer(),
              if (questions.length > 3)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.secondary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('+${questions.length - 3} more',
                      style: const TextStyle(
                          fontSize: 11, color: AppTheme.mutedForeground,
                          fontWeight: FontWeight.w600)),
                ),
            ]),
          ),
          ...preview.asMap().entries.map((e) {
            final q = e.value as Map<String, dynamic>;
            final isLast = e.key == preview.length - 1 && questions.length <= 3;
            return Column(children: [
              const Divider(height: 1, color: AppTheme.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 26, height: 26,
                    decoration: BoxDecoration(
                      gradient: AppTheme.headerGradient,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Center(
                      child: Text('${e.key + 1}',
                          style: const TextStyle(
                              color: Colors.white, fontSize: 11,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        q['prompt'] as String? ?? '',
                        style: const TextStyle(
                            fontSize: 13, color: AppTheme.primaryDark,
                            fontWeight: FontWeight.w600, height: 1.4),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _shortQuizType(q['question_type'] as String? ?? 'multiple_choice'),
                        style: const TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
                      ),
                    ]),
                  ),
                ]),
              ),
              if (isLast) const SizedBox(height: 4),
            ]);
          }),
          if (questions.length > 3)
            InkWell(
              onTap: widget.isTeacher
                  ? () => context.push('/teacher/quizzes/${widget.quizId}/edit')
                  : null,
              borderRadius: const BorderRadius.only(
                  bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: const BoxDecoration(
                  color: AppTheme.secondary,
                  borderRadius: BorderRadius.only(
                      bottomLeft: Radius.circular(20), bottomRight: Radius.circular(20)),
                ),
                child: Center(
                  child: Text(
                    'View all ${questions.length} questions',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600,
                        color: AppTheme.primary),
                  ),
                ),
              ),
            )
          else
            const SizedBox(height: 4),
        ],
      ),
    );
  }

  // ── Top 3 Most Missed Questions (teacher — Challenge Insights style) ────────

  Widget _buildTopMissedQuestions(List topMissed) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Most missed questions',
            style: TextStyle(
              color: AppTheme.primaryDark,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Tap a bar to view the question & answer.',
            style: TextStyle(
              color: AppTheme.mutedForeground,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: topMissed.asMap().entries.map((e) {
                final item = e.value as Map<String, dynamic>;
                final pct = (item['error_pct'] as num?)?.round() ?? 0;
                final wrong = item['wrong_count'] as int? ?? 0;
                final total = item['total_count'] as int? ?? 0;
                final label = '#${e.key + 1}';
                final barColor = pct >= 70
                    ? AppTheme.destructive
                    : pct >= 40
                        ? const Color(0xFFF59E0B)
                        : AppTheme.primary;

                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _showMissedQuestionDialog(
                      item: item,
                      label: label,
                      pct: pct,
                      wrong: wrong,
                      total: total,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: Container(
                              width: 20,
                              height: (pct / 100 * 68).clamp(8.0, 68.0),
                              decoration: BoxDecoration(
                                color: barColor,
                                borderRadius: BorderRadius.circular(7),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$pct%',
                          style: const TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '$label ($wrong/$total)',
                          style: const TextStyle(
                            color: AppTheme.mutedForeground,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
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

  void _showMissedQuestionDialog({
    required Map<String, dynamic> item,
    required String label,
    required int pct,
    required int wrong,
    required int total,
  }) {
    final prompt = item['prompt'] as String? ?? '';
    final correctAnswer = item['correct_answer'] as String? ?? '';

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppTheme.destructiveSoft,
              borderRadius: BorderRadius.circular(50),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: AppTheme.destructive,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$pct% wrong ($wrong/$total)',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryDark,
            ),
          ),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (prompt.isNotEmpty) ...[
              Text(
                prompt,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.primaryDark,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (correctAnswer.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.successSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(children: [
                  const Icon(Icons.check_circle_rounded,
                      color: AppTheme.scoreHigh, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Answer: $correctAnswer',
                      style: const TextStyle(
                        color: Color(0xFF14532D),
                        fontWeight: FontWeight.bold,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ]),
              ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  // ── Bottom Bar ─────────────────────────────────────────────────────────────

  Widget? _buildBottomBar(Map<String, dynamic> quiz, bool isPublished,
      [Map<String, dynamic>? mySub]) {
    if (!isPublished) return null;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    if (widget.isTeacher) {
      return Container(
        padding: EdgeInsets.fromLTRB(18, 12, 18, 14 + bottomPad),
        color: AppTheme.background,
        child: Row(children: [
          Expanded(
            flex: 3,
            child: FilledButton.icon(
              onPressed: () => context.push('/teacher/quizzes/${widget.quizId}/results'),
              icon: const Icon(Icons.bar_chart_rounded, size: 20),
              label: const Text('View Results',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: OutlinedButton.icon(
              onPressed: () async {
                await context.push('/teacher/quizzes/${widget.quizId}/edit');
                _load();
              },
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.primaryDark,
                side: const BorderSide(color: AppTheme.border),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              ),
            ),
          ),
          if (isPublished) ...[
            const SizedBox(width: 10),
            IconButton(
              onPressed: _launchChallengeFromQuiz,
              tooltip: 'Launch Live Challenge',
              icon: const Icon(Icons.bolt_rounded, color: Colors.white, size: 22),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF59E0B),
                padding: const EdgeInsets.all(14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(26)),
              ),
            ),
          ],
        ]),
      );
    }

    // Student side
    if (mySub != null) {
      final subId = mySub['id']?.toString() ?? '';
      return Container(
        padding: EdgeInsets.fromLTRB(18, 12, 18, 14 + bottomPad),
        color: AppTheme.background,
        child: Row(children: [
          Expanded(
            flex: 3,
            child: FilledButton.icon(
              onPressed: () => context.push(
                  '/student/quizzes/${widget.quizId}/result?submissionId=$subId'),
              icon: const Icon(Icons.bar_chart_rounded, size: 20),
              label: const Text('View Result',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: OutlinedButton.icon(
              onPressed: () => context.push(
                '/student/quizzes/${widget.quizId}/leaderboard',
                extra: quiz['title'] as String?,
              ),
              icon: const Icon(Icons.emoji_events_outlined,
                  size: 19, color: Color(0xFFD97706)),
              label: const Text('Ranking',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: AppTheme.primaryDark,
                side: const BorderSide(color: AppTheme.border),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
              ),
            ),
          ),
        ]),
      );
    }

    return Container(
      padding: EdgeInsets.fromLTRB(18, 12, 18, 14 + bottomPad),
      color: AppTheme.background,
      child: Row(children: [
        Expanded(
          flex: 3,
          child: FilledButton.icon(
            onPressed: () =>
                context.push('/student/quizzes/${widget.quizId}/attempt'),
            icon: const Icon(Icons.play_arrow_rounded, size: 22),
            label: const Text('Start Quiz',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.accentQuiz,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26)),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: OutlinedButton.icon(
            onPressed: () => context.push(
              '/student/quizzes/${widget.quizId}/leaderboard',
              extra: quiz['title'] as String?,
            ),
            icon: const Icon(Icons.emoji_events_outlined,
                size: 19, color: Color(0xFFD97706)),
            label: const Text('Ranking',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.bold)),
            style: OutlinedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.primaryDark,
              side: const BorderSide(color: AppTheme.border),
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(26)),
            ),
          ),
        ),
      ]),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String _shortQuizType(String type) {
    switch (type) {
      case 'multiple_choice':
        return 'MCQ';
      case 'true_false':
        return 'True / False';
      case 'fill_in_the_blank':
        return 'Fill Gaps';
      default:
        return type;
    }
  }
}

class _HeaderStatBox extends StatelessWidget {
  final String value;
  final String label;
  const _HeaderStatBox({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(28),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withAlpha(48)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15.5,
              fontWeight: FontWeight.w800,
              height: 1.15,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Local widgets
// ─────────────────────────────────────────────────────────────────────────────

class _GlassButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;
  const _GlassButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 38, height: 38,
        decoration: BoxDecoration(
          color: Colors.black26,
          borderRadius: BorderRadius.circular(50),
          border: Border.all(color: Colors.white24),
        ),
        child: Icon(icon, color: Colors.white, size: 18),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  final bool isPublished;
  const _StatusBadge({required this.isPublished});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isPublished
            ? AppTheme.success.withAlpha(200)
            : Colors.black38,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(
          isPublished ? Icons.check_circle_rounded : Icons.pending_rounded,
          color: Colors.white, size: 13,
        ),
        const SizedBox(width: 4),
        Text(
          isPublished ? 'Published' : 'Draft',
          style: const TextStyle(color: Colors.white, fontSize: 12,
              fontWeight: FontWeight.bold),
        ),
      ]),
    );
  }
}

// ── Background pattern painter ────────────────────────────────────────────────

