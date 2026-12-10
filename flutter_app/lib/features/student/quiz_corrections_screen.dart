import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/error_banner.dart';

final _correctionsFull =
    FutureProvider.family<Map<String, dynamic>, String>((ref, submissionId) async {
  final detail = await ref.read(dioProvider).get('/submissions/$submissionId/');
  final quizId = detail.data['quiz_id'] as String;
  final quizTitle = detail.data['quiz_title'] as String? ?? 'Quiz Corrections';
  final score = (detail.data['score'] as num?)?.toDouble() ?? 0;
  final review = await ref.read(dioProvider).get('/quizzes/$quizId/my-submission/');
  return {
    'quiz_title': quizTitle,
    'score': score,
    'answers': (review.data['answers'] as List?) ?? [],
  };
});

enum _CorrectionFilter { all, wrong, correct }

class QuizCorrectionsScreen extends ConsumerStatefulWidget {
  final String submissionId;
  const QuizCorrectionsScreen({super.key, required this.submissionId});

  @override
  ConsumerState<QuizCorrectionsScreen> createState() => _QuizCorrectionsScreenState();
}

class _QuizCorrectionsScreenState extends ConsumerState<QuizCorrectionsScreen> {
  _CorrectionFilter _filter = _CorrectionFilter.all;

  void _goHome(BuildContext context) => context.go('/student/dashboard');

  void _goBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      _goHome(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dataAsync = ref.watch(_correctionsFull(widget.submissionId));
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Header ────────────────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(16, topPad + 14, 16, 22),
          decoration: const BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(28),
              bottomRight: Radius.circular(28),
            ),
          ),
          child: Row(children: [
            GestureDetector(
              onTap: () => _goBack(context),
              child: Container(
                width: 38, height: 38,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(32),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white.withAlpha(55)),
                ),
                child: const Icon(Icons.arrow_back_rounded,
                    color: Colors.white, size: 20),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Corrections',
                      style: TextStyle(
                          color: Colors.white, fontSize: 20,
                          fontWeight: FontWeight.bold, letterSpacing: -0.3)),
                  Text(
                    dataAsync.valueOrNull?['quiz_title'] as String? ??
                        'Review your answers',
                    style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Container(
              width: 42, height: 42,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(32),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.fact_check_outlined,
                  color: Colors.white, size: 21),
            ),
          ]),
        ),

        // ── Content ───────────────────────────────────────────────────────
        Expanded(
          child: dataAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(
              message: e.toString(),
              onRetry: () => ref.invalidate(_correctionsFull(widget.submissionId)),
            ),
            data: (payload) {
              final answers = (payload['answers'] as List?) ?? [];
              if (answers.isEmpty) {
                return const Center(
                  child: Text('No answers found.',
                      style: TextStyle(color: AppTheme.mutedForeground)),
                );
              }

              final indexed = answers
                  .asMap()
                  .entries
                  .map((e) => (
                        index: e.key + 1,
                        data: Map<String, dynamic>.from(e.value as Map)
                      ))
                  .toList();

              final correctCount =
                  indexed.where((e) => e.data['is_correct'] == true).length;
              final total = indexed.length;
              final wrongCount = total - correctCount;
              final pct = total > 0 ? (correctCount / total * 100).round() : 0;

              final filtered = switch (_filter) {
                _CorrectionFilter.all => indexed,
                _CorrectionFilter.wrong =>
                  indexed.where((e) => e.data['is_correct'] != true).toList(),
                _CorrectionFilter.correct =>
                  indexed.where((e) => e.data['is_correct'] == true).toList(),
              };

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                children: [
                  _SummaryCard(
                    correct: correctCount,
                    wrong: wrongCount,
                    total: total,
                    pct: pct,
                  ),
                  const SizedBox(height: 16),

                  // Filter pills
                  Row(children: [
                    _FilterChipBtn(
                      label: 'All ($total)',
                      selected: _filter == _CorrectionFilter.all,
                      onTap: () => setState(() => _filter = _CorrectionFilter.all),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipBtn(
                      label: 'Wrong ($wrongCount)',
                      selected: _filter == _CorrectionFilter.wrong,
                      accentColor: AppTheme.destructive,
                      onTap: () =>
                          setState(() => _filter = _CorrectionFilter.wrong),
                    ),
                    const SizedBox(width: 8),
                    _FilterChipBtn(
                      label: 'Correct ($correctCount)',
                      selected: _filter == _CorrectionFilter.correct,
                      accentColor: AppTheme.scoreHigh,
                      onTap: () =>
                          setState(() => _filter = _CorrectionFilter.correct),
                    ),
                  ]),
                  const SizedBox(height: 16),

                  if (filtered.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(vertical: 32),
                      alignment: Alignment.center,
                      child: Text(
                        _filter == _CorrectionFilter.wrong
                            ? 'Perfect! No wrong answers 🎉'
                            : 'No matching questions.',
                        style: const TextStyle(
                            color: AppTheme.mutedForeground, fontSize: 14),
                      ),
                    )
                  else
                    ...filtered.map((item) => _CorrectionCard(
                          index: item.index,
                          answer: item.data,
                        )),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ── Summary card ──────────────────────────────────────────────────────────────

class _SummaryCard extends StatelessWidget {
  final int correct;
  final int wrong;
  final int total;
  final int pct;
  const _SummaryCard({
    required this.correct,
    required this.wrong,
    required this.total,
    required this.pct,
  });

  @override
  Widget build(BuildContext context) {
    final ringColor = pct >= 80
        ? AppTheme.scoreHigh
        : pct >= 60
            ? AppTheme.accentSpelling
            : AppTheme.destructive;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(children: [
        Stack(alignment: Alignment.center, children: [
          SizedBox(
            width: 68, height: 68,
            child: CircularProgressIndicator(
              value: total > 0 ? correct / total : 0,
              strokeWidth: 7,
              backgroundColor: AppTheme.secondary,
              color: ringColor,
              strokeCap: StrokeCap.round,
            ),
          ),
          Text('$pct%',
              style: TextStyle(
                  color: ringColor, fontWeight: FontWeight.bold, fontSize: 16)),
        ]),
        const SizedBox(width: 18),
        Expanded(
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
            _SummaryItem(
              count: correct,
              label: 'Correct',
              color: AppTheme.scoreHigh,
              icon: Icons.check_circle_rounded,
            ),
            Container(width: 1, height: 34, color: AppTheme.border),
            _SummaryItem(
              count: wrong,
              label: 'Wrong',
              color: AppTheme.destructive,
              icon: Icons.cancel_rounded,
            ),
            Container(width: 1, height: 34, color: AppTheme.border),
            _SummaryItem(
              count: total,
              label: 'Total',
              color: AppTheme.primary,
              icon: Icons.quiz_outlined,
            ),
          ]),
        ),
      ]),
    );
  }
}

class _SummaryItem extends StatelessWidget {
  final int count;
  final String label;
  final Color color;
  final IconData icon;
  const _SummaryItem({
    required this.count,
    required this.label,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, color: color, size: 18),
      const SizedBox(height: 4),
      Text('$count',
          style: TextStyle(
              color: color, fontSize: 19, fontWeight: FontWeight.bold)),
      Text(label,
          style: const TextStyle(color: AppTheme.mutedForeground, fontSize: 11)),
    ]);
  }
}

class _FilterChipBtn extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accentColor;
  final VoidCallback onTap;

  const _FilterChipBtn({
    required this.label,
    required this.selected,
    this.accentColor = AppTheme.primary,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? accentColor : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? accentColor : AppTheme.border,
          ),
          boxShadow: selected ? AppTheme.softShadow : [],
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : AppTheme.mutedForeground,
            fontSize: 12,
            fontWeight: selected ? FontWeight.bold : FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

// ── Correction card ───────────────────────────────────────────────────────────

class _CorrectionCard extends StatelessWidget {
  final int index;
  final Map<String, dynamic> answer;
  const _CorrectionCard({required this.index, required this.answer});

  @override
  Widget build(BuildContext context) {
    final isCorrect = answer['is_correct'] as bool? ?? false;
    final prompt = answer['prompt'] as String? ?? '';
    final studentAns = answer['student_answer'] as String? ?? '';
    final correctAns = answer['correct_answer'] as String? ?? '';
    final isEmpty = studentAns.trim().isEmpty;

    final statusColor = isCorrect ? AppTheme.scoreHigh : AppTheme.destructive;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: statusColor.withAlpha(75)),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: 30, height: 30,
              decoration: BoxDecoration(
                color: statusColor.withAlpha(25),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text('$index',
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: statusColor)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(prompt,
                  style: const TextStyle(
                      color: AppTheme.primaryDark,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.4)),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withAlpha(22),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  isCorrect ? Icons.check_circle_rounded : Icons.cancel_rounded,
                  color: statusColor,
                  size: 14,
                ),
                const SizedBox(width: 4),
                Text(
                  isCorrect ? 'Correct' : (isEmpty ? 'Skipped' : 'Wrong'),
                  style: TextStyle(
                      color: statusColor, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ]),
            ),
          ]),
        ),

        const Divider(height: 1, color: AppTheme.border),

        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _AnswerBox(
              label: isEmpty ? 'No answer' : 'Your answer',
              value: isEmpty ? '—' : studentAns,
              color: isCorrect
                  ? AppTheme.scoreHigh
                  : isEmpty
                      ? AppTheme.mutedForeground
                      : AppTheme.destructive,
              icon: isCorrect ? Icons.check_rounded : Icons.close_rounded,
            ),
            if (!isCorrect) ...[
              const SizedBox(height: 8),
              _AnswerBox(
                label: 'Correct answer',
                value: correctAns,
                color: AppTheme.scoreHigh,
                icon: Icons.lightbulb_outline_rounded,
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _AnswerBox extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final IconData icon;
  const _AnswerBox({
    required this.label,
    required this.value,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: color.withAlpha(16),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withAlpha(55)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label,
                style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.3)),
            const SizedBox(height: 2),
            Text(value,
                style: const TextStyle(
                    color: AppTheme.primaryDark,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }
}
