import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/error_banner.dart';

final _quizLeaderboardProvider =
    FutureProvider.family<List<dynamic>, String>((ref, quizId) async {
  final resp = await ref.read(dioProvider).get('/quizzes/$quizId/leaderboard/');
  return resp.data as List<dynamic>;
});

class QuizLeaderboardScreen extends ConsumerWidget {
  final String quizId;
  final String? quizTitle;
  const QuizLeaderboardScreen({super.key, required this.quizId, this.quizTitle});

  void _goBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/student/dashboard');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lbAsync = ref.watch(_quizLeaderboardProvider(quizId));
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Gradient header (matches Result View) ─────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 44),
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
                onTap: () => _goBack(context),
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
                  'Class Leaderboard',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 36),
            ]),
            if (quizTitle != null && quizTitle!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                quizTitle!,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ]),
        ),

        // ── Body ──────────────────────────────────────────────────────────
        Expanded(
          child: lbAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(
              message: e.toString(),
              onRetry: () => ref.invalidate(_quizLeaderboardProvider(quizId)),
            ),
            data: (entries) {
              if (entries.isEmpty) {
                return const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.leaderboard_outlined,
                          size: 64, color: AppTheme.mutedForeground),
                      SizedBox(height: 16),
                      Text(
                        'No results yet',
                        style: TextStyle(
                          color: AppTheme.mutedForeground,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              }

              return RefreshIndicator(
                onRefresh: () async =>
                    ref.invalidate(_quizLeaderboardProvider(quizId)),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: Transform.translate(
                    offset: const Offset(0, -24),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: AppTheme.border),
                          boxShadow: AppTheme.elevatedShadow,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              const Expanded(
                                child: Text(
                                  'Class Ranking',
                                  style: TextStyle(
                                    color: AppTheme.primaryDark,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Text(
                                '${entries.length} student${entries.length != 1 ? 's' : ''}',
                                style: const TextStyle(
                                  color: AppTheme.mutedForeground,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ]),
                            const SizedBox(height: 14),
                            ...entries.map((raw) => _PillLeaderboardRow(
                                  entry: Map<String, dynamic>.from(raw as Map),
                                )),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}

// ── Pill Leaderboard Row (matches Result View) ───────────────────────────────

class _PillLeaderboardRow extends StatelessWidget {
  final Map<String, dynamic> entry;
  const _PillLeaderboardRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final rank = entry['rank'] as int? ?? 0;
    final name = entry['display_name'] as String? ?? '';
    final score = (entry['score'] as num?)?.toDouble() ?? 0;
    final isMe = entry['is_me'] as bool? ?? false;

    final Color badgeBg;
    final Color badgeFg;
    if (isMe) {
      badgeBg = Colors.white.withAlpha(48);
      badgeFg = Colors.white;
    } else if (rank == 1) {
      badgeBg = const Color(0xFFEAB308);
      badgeFg = AppTheme.primaryDark;
    } else if (rank == 2) {
      badgeBg = const Color(0xFFCBD5E1);
      badgeFg = AppTheme.primaryDark;
    } else if (rank == 3) {
      badgeBg = const Color(0xFFE9C48A);
      badgeFg = AppTheme.primaryDark;
    } else {
      badgeBg = const Color(0xFFE2E8F0);
      badgeFg = AppTheme.primaryDark;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isMe ? AppTheme.primary : const Color(0xFFF3F6FA),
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
            style: TextStyle(
              color: badgeFg,
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            isMe ? '$name (You)' : name,
            style: TextStyle(
              color: isMe ? Colors.white : AppTheme.primaryDark,
              fontSize: 13.5,
              fontWeight: isMe ? FontWeight.bold : FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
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
              backgroundColor:
                  isMe ? Colors.white.withAlpha(65) : const Color(0xFFDDE3EC),
              color: isMe ? Colors.white : AppTheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 36,
          child: Text(
            '${score.toStringAsFixed(0)}%',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: isMe ? Colors.white : AppTheme.primaryDark,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
        ),
      ]),
    );
  }
}
