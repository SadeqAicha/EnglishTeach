import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

final _classErrorReportProvider = FutureProvider.family<Map<String, dynamic>, String>((ref, quizId) async {
  final resp = await ref.read(dioProvider).get('/analysis/quizzes/$quizId/class-error-report/');
  return Map<String, dynamic>.from(resp.data);
});

class ClassErrorReportScreen extends ConsumerWidget {
  final String quizId;
  const ClassErrorReportScreen({super.key, required this.quizId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reportAsync = ref.watch(_classErrorReportProvider(quizId));

    return Scaffold(
      appBar: AppBar(title: const Text('Class Error Report')),
      body: reportAsync.when(
        loading: () => const LoadingCenter(),
        error: (e, _) => ErrorBanner(message: e.toString(), onRetry: () => ref.invalidate(_classErrorReportProvider(quizId))),
        data: (data) => SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            AppCard(
              child: Row(children: [
                RoundIcon(icon: Icons.people_outline, color: AppTheme.primaryDark, size: 48),
                const SizedBox(width: 14),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${data['submissions_analyzed']}',
                      style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
                  const Text('submissions analyzed', style: TextStyle(color: Colors.grey)),
                ]),
              ]),
            ),
            const SizedBox(height: 24),
            const Text('Error Breakdown', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
            const SizedBox(height: 16),
            _CategoryBar('Grammar',     (data['grammar_pct']     ?? 0.0).toDouble(), AppTheme.accentGrammar),
            _CategoryBar('Vocabulary',  (data['vocabulary_pct']  ?? 0.0).toDouble(), AppTheme.accentVocabulary),
            _CategoryBar('Conjugation', (data['conjugation_pct'] ?? 0.0).toDouble(), AppTheme.accentConjugation),
            _CategoryBar('Spelling',    (data['spelling_pct']    ?? 0.0).toDouble(), AppTheme.accentSpelling),
            if ((data['top_missed_questions'] as List?)?.isNotEmpty ?? false) ...[
              const SizedBox(height: 28),
              const Text(
                'Top 3 Most Missed Questions',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark,
                ),
              ),
              const SizedBox(height: 12),
              ...(data['top_missed_questions'] as List).asMap().entries.map((e) {
                final q = Map<String, dynamic>.from(e.value as Map);
                final wrong = q['wrong_count'] as int? ?? 0;
                final total = q['total_count'] as int? ?? 0;
                final pct = (q['error_pct'] as num?)?.toDouble() ?? 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.destructiveSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '#${e.key + 1}',
                              style: const TextStyle(
                                color: AppTheme.destructive,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${pct.toStringAsFixed(0)}% wrong ($wrong/$total)',
                            style: const TextStyle(
                              color: AppTheme.destructive,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                          q['prompt'] as String? ?? '',
                          style: const TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if ((q['correct_answer'] as String? ?? '').isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            'Answer: ${q['correct_answer']}',
                            style: const TextStyle(
                              color: AppTheme.scoreHigh,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
            ],
          ]),
        ),
      ),
    );
  }
}

class _CategoryBar extends StatelessWidget {
  final String label;
  final double pct;
  final Color color;
  const _CategoryBar(this.label, this.pct, this.color);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Row(children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
          ]),
          Text('${pct.toStringAsFixed(1)}%', style: TextStyle(fontWeight: FontWeight.bold, color: color)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: pct / 100, color: color, minHeight: 10,
            backgroundColor: color.withAlpha(25),
          ),
        ),
      ]),
    );
  }
}
