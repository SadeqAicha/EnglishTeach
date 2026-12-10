import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';
import '../shared/quiz_detail_screen.dart';

final _classQuizzesProvider = FutureProvider.family<List<dynamic>, String>((ref, classId) async {
  final resp = await ref.read(dioProvider).get('/classes/$classId/quizzes/');
  return resp.data as List<dynamic>;
});

// Modern chip widget
class _ModernChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  
  const _ModernChip({
    required this.label,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: color.withOpacity(0.3),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

// Stat item widget
class _StatItem extends StatelessWidget {
  final IconData icon;
  final String label;
  
  const _StatItem({
    required this.icon,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(
          icon,
          size: 16,
          color: AppTheme.primary.withOpacity(0.7),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: AppTheme.primaryDark.withOpacity(0.7),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class QuizListScreen extends ConsumerWidget {
  final String classId;
  const QuizListScreen({super.key, required this.classId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quizzesAsync = ref.watch(_classQuizzesProvider(classId));

    return Scaffold(
      body: Column(children: [
        BlueHeader(title: 'Quizzes', subtitle: 'Test your knowledge'),
        const SizedBox(height: 20),
        Expanded(
          child: quizzesAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(message: e.toString(), onRetry: () => ref.invalidate(_classQuizzesProvider(classId))),
            data: (quizzes) {
              // Filter and categorize quizzes
              final now = DateTime.now();
              final activeQuizzes = <Map<String, dynamic>>[];
              final expiredQuizzes = <Map<String, dynamic>>[];
              
              for (final q in quizzes) {
                final deadline = q['deadline'] as String?;
                bool isExpired = false;
                
                if (deadline != null && deadline.isNotEmpty) {
                  try {
                    final deadlineDate = DateTime.parse(deadline);
                    isExpired = now.isAfter(deadlineDate);
                  } catch (_) {}
                }
                
                if (isExpired) {
                  expiredQuizzes.add(q as Map<String, dynamic>);
                } else {
                  activeQuizzes.add(q as Map<String, dynamic>);
                }
              }
              
              final allQuizzes = [...activeQuizzes, ...expiredQuizzes];
              
              return allQuizzes.isEmpty
                ? const Center(child: Text('No quizzes available yet.', style: TextStyle(color: Colors.grey)))
                : RefreshIndicator(
                    onRefresh: () async => ref.invalidate(_classQuizzesProvider(classId)),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: allQuizzes.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 16),
                      itemBuilder: (_, i) {
                        final q = allQuizzes[i];
                        final questionCount = q['question_count'] ?? 0;
                        final duration = q['duration_minutes'] ?? 0;
                        final description = q['description'] as String? ?? '';
                        final deadline = q['deadline'] as String?;
                        final timeLimitSeconds = q['time_limit_seconds'] as int?;
                        final mySub = q['my_submission'] as Map<String, dynamic>?;
                        final isDone = mySub != null;
                        final myScore = (mySub?['score'] as num?)?.toDouble();
                        
                        // Calculate if expired or expiring soon
                        bool isExpired = false;
                        bool isExpiringSoon = false;
                        String? deadlineText;
                        
                        if (deadline != null && deadline.isNotEmpty) {
                          try {
                            final deadlineDate = DateTime.parse(deadline);
                            isExpired = now.isAfter(deadlineDate);
                            
                            if (!isExpired) {
                              final diff = deadlineDate.difference(now);
                              if (diff.inHours <= 24) {
                                isExpiringSoon = true;
                                if (diff.inHours > 0) {
                                  deadlineText = '${diff.inHours}h left';
                                } else if (diff.inMinutes > 0) {
                                  deadlineText = '${diff.inMinutes}m left';
                                }
                              } else if (diff.inDays <= 7) {
                                deadlineText = '${diff.inDays}d left';
                              }
                            }
                          } catch (_) {}
                        }
                        
                        return Opacity(
                          opacity: isExpired && !isDone ? 0.65 : 1.0,
                          child: ArticleCard(
                            onTap: isExpired && !isDone
                                ? null
                                : () => Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => QuizDetailScreen(quizId: q['id'] as String, isTeacher: false))),
                            coverImageUrl: q['cover_image'] as String?,
                            coverGradient: isExpired && !isDone
                                ? CoverGradients.expired
                                : CoverGradients.quiz,
                            fallbackIcon: isExpired && !isDone
                                ? Icons.lock_outline_rounded
                                : Icons.quiz_rounded,
                            coverHeight: 116,
                            coverTopLeft: isDone
                                ? CoverBadge(
                                    label: myScore != null
                                        ? 'Done · ${myScore.toStringAsFixed(0)}%'
                                        : 'Completed',
                                    icon: Icons.check_circle_rounded,
                                    backgroundColor: AppTheme.successSoft,
                                    textColor: AppTheme.scoreHigh,
                                  )
                                : isExpired
                                    ? const CoverBadge(
                                        label: 'Expired',
                                        icon: Icons.block_rounded,
                                        backgroundColor: AppTheme.destructiveSoft,
                                        textColor: AppTheme.destructive,
                                      )
                                    : isExpiringSoon
                                        ? CoverBadge(
                                            label: deadlineText ?? 'Due Soon',
                                            icon: Icons.access_alarm_rounded,
                                            backgroundColor: AppTheme.warningBg,
                                            textColor: AppTheme.warningForeground,
                                          )
                                        : const CoverBadge(
                                            label: 'Active Quiz',
                                            icon: Icons.quiz_rounded,
                                            backgroundColor: AppTheme.successSoft,
                                            textColor: AppTheme.scoreHigh,
                                          ),
                            coverTopRight: (q['level'] as String? ?? '').isNotEmpty
                                ? CoverBadge(label: q['level'] as String)
                                : null,
                            title: q['title'] ?? 'Untitled Quiz',
                            description: description,
                            tags: [
                              if ((q['topic'] as String? ?? '').isNotEmpty)
                                _ModernChip(
                                  label: q['topic'] as String,
                                  icon: Icons.category_rounded,
                                  color: AppTheme.primaryDark,
                                ),
                              if (timeLimitSeconds != null)
                                _ModernChip(
                                  label: '${timeLimitSeconds}s / Q',
                                  icon: Icons.timer_outlined,
                                  color: AppTheme.warningForeground,
                                )
                              else if (duration > 0)
                                _ModernChip(
                                  label: '$duration min',
                                  icon: Icons.access_time_rounded,
                                  color: AppTheme.primary,
                                ),
                            ],
                            footerLeft: _StatItem(
                              icon: Icons.help_outline_rounded,
                              label: '$questionCount questions',
                            ),
                            footerRight: Icon(
                              isExpired
                                  ? Icons.lock_outline_rounded
                                  : Icons.arrow_forward_rounded,
                              size: 18,
                              color: isExpired
                                  ? AppTheme.mutedForeground
                                  : AppTheme.accentQuiz,
                            ),
                          ),
                        );
                      },
                    ),
                  );
            },
          ),
        ),
      ]),
    );
  }
}

