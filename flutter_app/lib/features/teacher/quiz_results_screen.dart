import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

final _quizResultsProvider = FutureProvider.family<List, String>((ref, quizId) async {
  final resp = await ref.read(dioProvider).get('/quizzes/$quizId/results/');
  return resp.data as List;
});

double _toDouble(dynamic v) {
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v) ?? 0.0;
  return 0.0;
}

class QuizResultsScreen extends ConsumerWidget {
  final String quizId;
  const QuizResultsScreen({super.key, required this.quizId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resultsAsync = ref.watch(_quizResultsProvider(quizId));
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Gradient header ──────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 46),
          decoration: const BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(28),
              bottomRight: Radius.circular(28),
            ),
          ),
          child: Column(children: [
            Row(children: [
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(32),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_back_rounded,
                      color: Colors.white, size: 19),
                ),
              ),
              const Expanded(
                child: Text(
                  'Quiz Results',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () =>
                    context.push('/teacher/quizzes/$quizId/error-report'),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(32),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.analytics_outlined,
                        color: Colors.white, size: 15),
                    SizedBox(width: 4),
                    Text(
                      'Errors',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ]),
                ),
              ),
            ]),
            const SizedBox(height: 6),
            const Text(
              'Class performance & student ranking',
              style: TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ]),
        ),

        // ── Body ─────────────────────────────────────────────────────────
        Expanded(
          child: resultsAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(
              message: 'Failed to load results: ${e.toString()}',
              onRetry: () => ref.invalidate(_quizResultsProvider(quizId)),
            ),
            data: (rawResults) {
              if (rawResults.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.people_outline,
                            size: 58, color: AppTheme.emptyIcon),
                        SizedBox(height: 14),
                        Text(
                          'No submissions yet.',
                          style: TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        SizedBox(height: 6),
                        Text(
                          'Results will appear here once students complete the quiz.',
                          style: TextStyle(
                              color: AppTheme.mutedForeground, fontSize: 13),
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                );
              }

              final sorted = rawResults
                  .map((e) => Map<String, dynamic>.from(e as Map))
                  .toList()
                ..sort((a, b) =>
                    _toDouble(b['score']).compareTo(_toDouble(a['score'])));

              final scores = sorted.map((s) => _toDouble(s['score'])).toList();
              final avg = scores.reduce((a, b) => a + b) / scores.length;
              final highest = scores.first;
              final passCount = scores.where((s) => s >= 60).length;
              final passRate = (passCount / scores.length * 100).round();

              return RefreshIndicator(
                onRefresh: () async =>
                    ref.invalidate(_quizResultsProvider(quizId)),
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Transform.translate(
                      offset: const Offset(0, -26),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(children: [
                          _ClassSummaryCard(
                            avg: avg,
                            total: sorted.length,
                            highest: highest,
                            passRate: passRate,
                          ),
                          const SizedBox(height: 16),

                          // ── Student Ranking Card (pill style) ──────────
                          Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: AppTheme.border),
                              boxShadow: AppTheme.softShadow,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(children: [
                                  const Expanded(
                                    child: Text(
                                      'Class Leaderboard',
                                      style: TextStyle(
                                        fontSize: 15.5,
                                        fontWeight: FontWeight.bold,
                                        color: AppTheme.primaryDark,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    '${sorted.length} student${sorted.length != 1 ? 's' : ''}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.mutedForeground,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ]),
                                const SizedBox(height: 14),
                                ...sorted.asMap().entries.map((e) {
                                  final rank = e.key + 1;
                                  final s = e.value;
                                  return _PillRankedRow(
                                    rank: rank,
                                    name: s['display_name'] as String? ??
                                        'Unknown',
                                    score: _toDouble(s['score']),
                                    submittedAt:
                                        s['submitted_at'] as String?,
                                  );
                                }),
                              ],
                            ),
                          ),
                        ]),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ── Floating Class Summary Card ──────────────────────────────────────────────

class _ClassSummaryCard extends StatelessWidget {
  final double avg;
  final int total;
  final double highest;
  final int passRate;

  const _ClassSummaryCard({
    required this.avg,
    required this.total,
    required this.highest,
    required this.passRate,
  });

  @override
  Widget build(BuildContext context) {
    final ringColor = avg >= 80
        ? AppTheme.scoreHigh
        : avg >= 60
            ? AppTheme.accentSpelling
            : AppTheme.destructive;

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(children: [
        SizedBox(
          width: 112,
          height: 112,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox(
              width: 112,
              height: 112,
              child: CircularProgressIndicator(
                value: (avg / 100).clamp(0.0, 1.0),
                strokeWidth: 9,
                backgroundColor: AppTheme.border.withAlpha(110),
                color: ringColor,
                strokeCap: StrokeCap.round,
              ),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text(
                '${avg.toStringAsFixed(0)}%',
                style: const TextStyle(
                  color: AppTheme.primaryDark,
                  fontWeight: FontWeight.w800,
                  fontSize: 26,
                  height: 1,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'class avg',
                style: TextStyle(
                  color: AppTheme.mutedForeground,
                  fontSize: 11.5,
                ),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _MiniStat(
              label: 'Students',
              value: '$total',
              color: AppTheme.primary,
            ),
            Container(width: 1, height: 28, color: AppTheme.border),
            _MiniStat(
              label: 'Highest',
              value: '${highest.toStringAsFixed(0)}%',
              color: const Color(0xFFD97706),
            ),
            Container(width: 1, height: 28, color: AppTheme.border),
            _MiniStat(
              label: 'Passed',
              value: '$passRate%',
              color: AppTheme.scoreHigh,
            ),
          ],
        ),
      ]),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(
        value,
        style: TextStyle(
          color: color,
          fontSize: 16.5,
          fontWeight: FontWeight.w800,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        style: const TextStyle(
          color: AppTheme.mutedForeground,
          fontSize: 11.5,
        ),
      ),
    ]);
  }
}

// ── Pill Ranked Student Row (matches Student Quiz Result Leaderboard) ────────

class _PillRankedRow extends StatelessWidget {
  final int rank;
  final String name;
  final double score;
  final String? submittedAt;

  const _PillRankedRow({
    required this.rank,
    required this.name,
    required this.score,
    this.submittedAt,
  });

  String _formatDate(String iso) {
    try {
      final dt = DateTime.parse(iso).toLocal();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      final h = dt.hour.toString().padLeft(2, '0');
      final m = dt.minute.toString().padLeft(2, '0');
      return '${dt.day} ${months[dt.month - 1]}, $h:$m';
    } catch (_) {
      return iso;
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color badgeBg;
    if (rank == 1) {
      badgeBg = const Color(0xFFEAB308);
    } else if (rank == 2) {
      badgeBg = const Color(0xFFCBD5E1);
    } else if (rank == 3) {
      badgeBg = const Color(0xFFE9C48A);
    } else {
      badgeBg = const Color(0xFFE2E8F0);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF3F6FA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: badgeBg,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            '$rank',
            style: const TextStyle(
              color: AppTheme.primaryDark,
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.primaryDark,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (submittedAt != null)
                Text(
                  _formatDate(submittedAt!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.mutedForeground,
                    fontSize: 11,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 48,
          height: 6,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: (score / 100).clamp(0.0, 1.0),
              backgroundColor: const Color(0xFFDDE3EC),
              color: AppTheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 36,
          child: Text(
            '${score.toStringAsFixed(0)}%',
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: AppTheme.primaryDark,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
      ]),
    );
  }
}
