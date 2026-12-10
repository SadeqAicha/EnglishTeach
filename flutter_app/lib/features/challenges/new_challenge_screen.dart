import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/error_banner.dart';

// ── Providers ─────────────────────────────────────────────────────────────────

final _teacherClassesProvider = FutureProvider.autoDispose<List<dynamic>>((ref) async {
  final resp = await ref.read(dioProvider).get('/classes/');
  return resp.data as List<dynamic>;
});

final _classQuizzesProvider =
    FutureProvider.autoDispose.family<List<dynamic>, String>((ref, classId) async {
  final resp = await ref.read(dioProvider).get('/quizzes/');
  final all = resp.data as List<dynamic>;
  return all.where((q) {
    final cid = q['class_id']?.toString() ?? '';
    final audIds = ((q['audience_ids'] as List?) ?? []).map((e) => e.toString());
    final isAll = q['audience_all'] == true || (cid.isEmpty && audIds.isEmpty);
    return (cid == classId || audIds.contains(classId) || isAll) &&
        q['published_at'] != null;
  }).toList();
});

// ── Screen ────────────────────────────────────────────────────────────────────

class NewChallengeScreen extends ConsumerStatefulWidget {
  const NewChallengeScreen({super.key});

  @override
  ConsumerState<NewChallengeScreen> createState() => _NewChallengeScreenState();
}

class _NewChallengeScreenState extends ConsumerState<NewChallengeScreen> {
  String? _selectedClassId;
  String? _selectedQuizId;
  int _durationMinutes = 10;
  bool _sending = false;
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';

  static const _durations = [3, 5, 10, 15, 20];

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final classesAsync = ref.watch(_teacherClassesProvider);
    final topPad = MediaQuery.of(context).padding.top;
    final ready = _canSend();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Gradient Header (Image 2) ───────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 22),
          decoration: BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(30),
              bottomRight: Radius.circular(30),
            ),
            boxShadow: AppTheme.elevatedShadow,
          ),
          child: Row(children: [
            GestureDetector(
              onTap: () => context.pop(),
              child: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(32),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back_rounded,
                    color: Colors.white, size: 20),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'New challenge',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      "3 quick steps and you're live",
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ]),
            ),
          ]),
        ),

        // ── Scrollable Steps ────────────────────────────────────────────────
        Expanded(
          child: classesAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(
              message: 'Could not load your classes.',
              onRetry: () => ref.invalidate(_teacherClassesProvider),
            ),
            data: (classes) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Step 1: Choose a class ───────────────────────────────
                  _StepCard(
                    step: '1',
                    title: 'Choose a class',
                    active: true,
                    child: classes.isEmpty
                        ? const Text(
                            'Create a class first before launching a challenge.',
                            style: TextStyle(color: AppTheme.mutedForeground),
                          )
                        : Column(
                            children: classes.map((c) {
                              final id = c['id'].toString();
                              final name = c['name'] as String? ?? '';
                              final studentCount =
                                  (c['student_count'] as num?)?.toInt() ?? 0;
                              final selected = _selectedClassId == id;

                              return _SelectableRow(
                                icon: Icons.school_outlined,
                                title: name,
                                subtitle:
                                    '$studentCount student${studentCount == 1 ? '' : 's'}',
                                selected: selected,
                                onTap: () => setState(() {
                                  _selectedClassId = id;
                                  _selectedQuizId = null;
                                  _searchCtrl.clear();
                                  _searchQuery = '';
                                }),
                              );
                            }).toList(),
                          ),
                  ),
                  const SizedBox(height: 14),

                  // ── Step 2: Pick a published quiz ────────────────────────
                  _StepCard(
                    step: '2',
                    title: 'Pick a published quiz',
                    active: _selectedClassId != null,
                    child: _selectedClassId == null
                        ? const Text(
                            'Choose a class first to see its quizzes.',
                            style: TextStyle(
                              color: AppTheme.mutedForeground,
                              fontSize: 13.5,
                            ),
                          )
                        : Consumer(builder: (ctx, r, _) {
                            final quizzesAsync =
                                r.watch(_classQuizzesProvider(_selectedClassId!));
                            return quizzesAsync.when(
                              loading: () => const LinearProgressIndicator(),
                              error: (e, _) => Text('Error: $e'),
                              data: (quizzes) {
                                if (quizzes.isEmpty) {
                                  return const Text(
                                    'No published quizzes for this class yet.',
                                    style: TextStyle(
                                        color: AppTheme.mutedForeground),
                                  );
                                }
                                final qLower = _searchQuery.trim().toLowerCase();
                                final filtered = qLower.isEmpty
                                    ? quizzes
                                    : quizzes.where((q) {
                                        final t = (q['title'] ?? '')
                                            .toString()
                                            .toLowerCase();
                                        final topic = (q['topic'] ?? '')
                                            .toString()
                                            .toLowerCase();
                                        final lvl = (q['level'] ?? '')
                                            .toString()
                                            .toLowerCase();
                                        return t.contains(qLower) ||
                                            topic.contains(qLower) ||
                                            lvl.contains(qLower);
                                      }).toList();

                                return Column(children: [
                                  // ── Search Bar ──────────────────────────
                                  TextField(
                                    controller: _searchCtrl,
                                    onChanged: (v) =>
                                        setState(() => _searchQuery = v),
                                    decoration: InputDecoration(
                                      hintText: 'Search quizzes by title, topic or level…',
                                      hintStyle: const TextStyle(fontSize: 13),
                                      prefixIcon: const Icon(
                                          Icons.search_rounded,
                                          size: 20,
                                          color: AppTheme.mutedForeground),
                                      suffixIcon: _searchQuery.isNotEmpty
                                          ? IconButton(
                                              icon: const Icon(
                                                  Icons.close_rounded,
                                                  size: 18),
                                              onPressed: () => setState(() {
                                                _searchCtrl.clear();
                                                _searchQuery = '';
                                              }),
                                            )
                                          : null,
                                      filled: true,
                                      fillColor: const Color(0xFFF3F6FA),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 14, vertical: 10),
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        borderSide: BorderSide.none,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (filtered.isEmpty)
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 16),
                                      child: Text(
                                        'No matching quizzes found.',
                                        style: TextStyle(
                                            color: AppTheme.mutedForeground),
                                      ),
                                    )
                                  else
                                    _HorizontalQuizCarousel(
                                      quizzes: filtered
                                          .map((q) => Map<String, dynamic>.from(
                                              q as Map))
                                          .toList(),
                                      selectedQuizId: _selectedQuizId,
                                      onSelect: (qId) => setState(
                                          () => _selectedQuizId = qId),
                                    ),
                                ]);
                              },
                            );
                          }),
                  ),
                  const SizedBox(height: 14),

                  // ── Step 3: Set duration ─────────────────────────────────
                  _StepCard(
                    step: '3',
                    title: 'Set duration',
                    active: true,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: _durations.map((m) {
                        final selected = _durationMinutes == m;
                        return GestureDetector(
                          onTap: () => setState(() => _durationMinutes = m),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            width: 54,
                            height: 54,
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFF7CB2FA)
                                  : const Color(0xFFF3F6FA),
                              shape: BoxShape.circle,
                              boxShadow: selected
                                  ? [
                                      BoxShadow(
                                        color: AppTheme.primary.withAlpha(60),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      )
                                    ]
                                  : null,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$m',
                                  style: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : AppTheme.primaryDark,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    height: 1.1,
                                  ),
                                ),
                                Text(
                                  'MIN',
                                  style: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : AppTheme.mutedForeground,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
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
            ),
          ),
        ),

        // ── Sticky Bottom Bar ("Go live") ──────────────────────────────────
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppTheme.border)),
          ),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (!ready)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Complete the steps above',
                    style: TextStyle(
                      color: AppTheme.mutedForeground,
                      fontSize: 12,
                    ),
                  ),
                ),
              SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  onPressed: ready ? _launch : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1D6FE9),
                    disabledBackgroundColor: const Color(0xFFEAF0F6),
                    disabledForegroundColor: AppTheme.mutedForeground,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(50),
                    ),
                  ),
                  icon: _sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.bolt_rounded),
                  label: const Text(
                    'Go live',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }

  bool _canSend() =>
      _selectedClassId != null && _selectedQuizId != null && !_sending;

  Future<void> _launch() async {
    final classes = ref.read(_teacherClassesProvider).valueOrNull ?? [];
    final selectedClass = classes.cast<Map<String, dynamic>?>().firstWhere(
          (c) => c?['id']?.toString() == _selectedClassId,
          orElse: () => null,
        );
    final className = selectedClass?['name'] as String? ?? 'this class';
    final studentCount =
        (selectedClass?['student_count'] as num?)?.toInt() ?? 0;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(children: [
          Icon(Icons.bolt_rounded, color: Color(0xFF1D6FE9), size: 24),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Launch live challenge?',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
          ),
        ]),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Target audience: $className',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppTheme.primaryDark,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              studentCount == 0
                  ? 'No students are enrolled in this class yet.'
                  : '$studentCount student${studentCount == 1 ? '' : 's'} will be notified to join.',
              style: TextStyle(
                fontSize: 13.5,
                color: studentCount == 0
                    ? AppTheme.warningForeground
                    : AppTheme.mutedForeground,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Duration: $_durationMinutes min',
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.mutedForeground,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF1D6FE9),
            ),
            icon: const Icon(Icons.bolt_rounded, size: 18),
            label: const Text('Go live'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _sending = true);
    try {
      final resp = await ref.read(dioProvider).post('/challenges/', data: {
        'quiz_id':          _selectedQuizId,
        'class_id':         _selectedClassId,
        'duration_minutes': _durationMinutes,
      });
      final challengeId = resp.data['id'].toString();
      if (mounted) {
        context.pushReplacement('/teacher/challenges/$challengeId/monitor');
      }
    } on DioException catch (e) {
      setState(() => _sending = false);
      if (mounted) {
        final msg = e.response?.data is Map
            ? (e.response?.data['detail'] ??
                e.response?.data.values.first?.toString() ??
                'Failed to launch')
            : 'Failed to launch';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(msg.toString()),
              backgroundColor: AppTheme.destructive),
        );
      }
    }
  }
}

class _StepCard extends StatelessWidget {
  final String step;
  final String title;
  final bool active;
  final Widget child;

  const _StepCard({
    required this.step,
    required this.title,
    required this.active,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: active ? const Color(0xFF1D6FE9) : const Color(0xFF93C5FD),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              step,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            title,
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: active ? AppTheme.primaryDark : AppTheme.mutedForeground,
            ),
          ),
        ]),
        const SizedBox(height: 14),
        child,
      ]),
    );
  }
}

class _SelectableRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _SelectableRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? const Color(0xFFEFF6FF) : const Color(0xFFF3F6FA),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? const Color(0xFF1D6FE9) : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: AppTheme.primary, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.primaryDark,
                        fontWeight: FontWeight.bold,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: AppTheme.mutedForeground,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle_rounded,
                    color: Color(0xFF1D6FE9), size: 20),
            ]),
          ),
        ),
      ),
    );
  }
}

class _HorizontalQuizCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> quizzes;
  final String? selectedQuizId;
  final void Function(String quizId) onSelect;

  const _HorizontalQuizCarousel({
    required this.quizzes,
    required this.selectedQuizId,
    required this.onSelect,
  });

  @override
  State<_HorizontalQuizCarousel> createState() =>
      _HorizontalQuizCarouselState();
}

class _HorizontalQuizCarouselState extends State<_HorizontalQuizCarousel> {
  late final PageController _ctrl;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _ctrl = PageController(viewportFraction: 0.86)
      ..addListener(() {
        final p = _ctrl.page?.round() ?? 0;
        if (p != _current && mounted) setState(() => _current = p);
      });
  }

  @override
  void didUpdateWidget(covariant _HorizontalQuizCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_current >= widget.quizzes.length && widget.quizzes.isNotEmpty) {
      _current = 0;
      if (_ctrl.hasClients) _ctrl.jumpToPage(0);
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
            final quizMap = widget.quizzes[i];
            final qId = quizMap['id'].toString();
            final isActive = i == _current;
            final isSelected = widget.selectedQuizId == qId;

            return AnimatedScale(
              scale: isActive ? 1.0 : 0.90,
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOut,
              child: AnimatedOpacity(
                opacity: isActive ? 1.0 : 0.6,
                duration: const Duration(milliseconds: 260),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                  child: _HomeStyleQuizSelectCard(
                    quiz: quizMap,
                    selected: isSelected,
                    onTap: () {
                      if (!isActive) {
                        _ctrl.animateToPage(
                          i,
                          duration: const Duration(milliseconds: 280),
                          curve: Curves.easeOut,
                        );
                      }
                      widget.onSelect(qId);
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
      if (widget.quizzes.length > 1) ...[
        const SizedBox(height: 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(widget.quizzes.length, (i) {
            final active = i == _current;
            return AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: active ? 18 : 6,
              height: 6,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: active ? AppTheme.accentQuiz : AppTheme.border,
                borderRadius: BorderRadius.circular(3),
              ),
            );
          }),
        ),
      ],
    ]);
  }
}

class _HomeStyleQuizSelectCard extends StatelessWidget {
  final Map<String, dynamic> quiz;
  final bool selected;
  final VoidCallback onTap;

  const _HomeStyleQuizSelectCard({
    required this.quiz,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final title = quiz['title'] as String? ?? 'Quiz';
    final topic = quiz['topic'] as String? ?? '';
    final qType = quiz['question_type'] as String? ?? '';
    final timeLimitSeconds = quiz['time_limit_seconds'] as int?;
    final coverImage = quiz['cover_image'] as String?;
    final isAllAudience = quiz['audience_all'] == true ||
        (quiz['class_id']?.toString() ?? '').isEmpty;

    final String qTypeLabel = switch (qType) {
      'multiple_choice'   => 'MCQ',
      'true_false'        => 'True / False',
      'fill_in_the_blank' => 'Fill Gaps',
      _                   => qType,
    };

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFEFF6FF) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? const Color(0xFF1D6FE9) : AppTheme.border,
            width: selected ? 2 : 1,
          ),
          boxShadow: selected ? AppTheme.elevatedShadow : AppTheme.softShadow,
        ),
        clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Cover Banner (like Home Quiz Carousel) ──────────────────
              CoverVisual(
                imageUrl: coverImage,
                height: 76,
                gradient: CoverGradients.quiz,
                fallbackIcon: Icons.quiz_rounded,
                topRight: selected
                    ? Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1D6FE9),
                          borderRadius: BorderRadius.circular(50),
                        ),
                        child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle_rounded,
                                  color: Colors.white, size: 13),
                              SizedBox(width: 4),
                              Text(
                                'Selected',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ]),
                      )
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryDark,
                      ),
                    ),
                    if (topic.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        topic,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.mutedForeground,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      if (qTypeLabel.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceAltAccent,
                            borderRadius: BorderRadius.circular(50),
                          ),
                          child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.checklist_rounded,
                                    size: 11, color: AppTheme.accentQuiz),
                                const SizedBox(width: 4),
                                Text(
                                  qTypeLabel,
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.accentQuiz,
                                  ),
                                ),
                              ]),
                        ),
                      if (isAllAudience)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(50),
                          ),
                          child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.groups_rounded,
                                    size: 11, color: Color(0xFF1D6FE9)),
                                SizedBox(width: 4),
                                Text(
                                  'All Classes',
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1D6FE9),
                                  ),
                                ),
                              ]),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: timeLimitSeconds != null
                              ? AppTheme.warningBg
                              : AppTheme.secondary,
                          borderRadius: BorderRadius.circular(50),
                        ),
                        child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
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
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: timeLimitSeconds != null
                                      ? AppTheme.warningForeground
                                      : AppTheme.mutedForeground,
                                ),
                              ),
                            ]),
                      ),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ),
    );
  }
}
