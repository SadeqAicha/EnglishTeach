import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Quiz Result Screen — centered score ring, pill leaderboard, pop-safe nav
// ─────────────────────────────────────────────────────────────────────────────

final _submissionProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, submissionId) async {
  final resp = await ref.read(dioProvider).get('/submissions/$submissionId/');
  return Map<String, dynamic>.from(resp.data as Map);
});

final _resultLeaderboardProvider =
    FutureProvider.family<List<dynamic>, String>((ref, quizId) async {
  if (quizId.isEmpty) return [];
  final resp = await ref.read(dioProvider).get('/quizzes/$quizId/leaderboard/');
  return resp.data as List<dynamic>;
});

class QuizResultScreen extends ConsumerWidget {
  final String submissionId;
  const QuizResultScreen({super.key, required this.submissionId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subAsync = ref.watch(_submissionProvider(submissionId));
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: subAsync.when(
        loading: () => const LoadingCenter(),
        error: (e, _) => ErrorBanner(message: e.toString()),
        data: (data) => _ResultBody(data: data, submissionId: submissionId),
      ),
    );
  }
}

class _ResultBody extends ConsumerStatefulWidget {
  final Map<String, dynamic> data;
  final String submissionId;
  const _ResultBody({required this.data, required this.submissionId});

  @override
  ConsumerState<_ResultBody> createState() => _ResultBodyState();
}

class _ResultBodyState extends ConsumerState<_ResultBody>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scoreAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 950));
    final score = (widget.data['score'] as num?)?.toDouble() ?? 0;
    _scoreAnim = Tween<double>(begin: 0, end: score)
        .animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double get _score => (widget.data['score'] as num?)?.toDouble() ?? 0;
  String get _title => widget.data['quiz_title'] as String? ?? 'Quiz';

  Color get _accentColor {
    if (_score >= 80) return AppTheme.scoreHigh;
    if (_score >= 60) return AppTheme.accentSpelling;
    return AppTheme.destructive;
  }

  String get _verdict {
    if (_score >= 90) return 'Outstanding!';
    if (_score >= 80) return 'Excellent!';
    if (_score >= 70) return 'Great work!';
    if (_score >= 60) return 'Good job!';
    if (_score >= 50) return 'Keep going!';
    return 'Practice more';
  }

  IconData get _verdictIcon {
    if (_score >= 90) return Icons.emoji_events_rounded;
    if (_score >= 80) return Icons.celebration_rounded;
    if (_score >= 70) return Icons.thumb_up_alt_rounded;
    if (_score >= 60) return Icons.check_circle_rounded;
    if (_score >= 50) return Icons.trending_up_rounded;
    return Icons.menu_book_rounded;
  }

  void _handleClose() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/student/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final quizId = widget.data['quiz_id'] as String? ?? '';
    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          child: Column(children: [
            _buildHeader(),
            Transform.translate(
              offset: const Offset(0, -28),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [
                  _buildScoreCard(),
                  if (quizId.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildLeaderboardCard(quizId),
                  ],
                ]),
              ),
            ),
          ]),
        ),
      ),
      _buildActions(context),
    ]);
  }

  Widget _buildHeader() {
    final topPad = MediaQuery.of(context).padding.top;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 48),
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
            onTap: _handleClose,
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(32),
                shape: BoxShape.circle,
              ),
              child:
                  const Icon(Icons.close_rounded, color: Colors.white, size: 19),
            ),
          ),
          const Expanded(
            child: Text(
              'Quiz Result',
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
        const SizedBox(height: 12),
        Text(
          _title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.3,
          ),
        ),
      ]),
    );
  }

  Widget _buildScoreCard() {
    final submittedAt = _formatDate(widget.data['submitted_at'] as String?);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(children: [
        AnimatedBuilder(
          animation: _scoreAnim,
          builder: (_, __) => SizedBox(
            width: 124,
            height: 124,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox(
                width: 124,
                height: 124,
                child: CircularProgressIndicator(
                  value: (_scoreAnim.value / 100).clamp(0.0, 1.0),
                  strokeWidth: 9.5,
                  backgroundColor: AppTheme.border.withAlpha(110),
                  color: _accentColor,
                  strokeCap: StrokeCap.round,
                ),
              ),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  '${_scoreAnim.value.toStringAsFixed(0)}%',
                  style: const TextStyle(
                    color: AppTheme.primaryDark,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_score.toStringAsFixed(0)} / 100 pts',
                  style: const TextStyle(
                    color: AppTheme.mutedForeground,
                    fontSize: 12,
                  ),
                ),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _accentColor.withAlpha(22),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(_verdictIcon, color: _accentColor, size: 15),
                const SizedBox(width: 6),
                Text(
                  _verdict,
                  style: TextStyle(
                    color: _accentColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ]),
            ),
            if (submittedAt.isNotEmpty)
              Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.schedule_rounded,
                    size: 14, color: AppTheme.mutedForeground),
                const SizedBox(width: 5),
                Text(
                  submittedAt,
                  style: const TextStyle(
                    color: AppTheme.mutedForeground,
                    fontSize: 12.5,
                  ),
                ),
              ]),
          ],
        ),
      ]),
    );
  }

  Widget _buildLeaderboardCard(String quizId) {
    final lbAsync = ref.watch(_resultLeaderboardProvider(quizId));

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(
            child: Text(
              'Class Leaderboard',
              style: TextStyle(
                color: AppTheme.primaryDark,
                fontSize: 15.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          GestureDetector(
            onTap: () => context.push(
              '/student/quizzes/$quizId/leaderboard',
              extra: widget.data['quiz_title'] as String?,
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Text(
                'Full list',
                style: TextStyle(
                  color: AppTheme.primary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(width: 2),
              Icon(Icons.arrow_forward_ios_rounded,
                  size: 11, color: AppTheme.primary),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        lbAsync.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (_, __) => const Text(
            'Could not load leaderboard.',
            style: TextStyle(color: AppTheme.mutedForeground, fontSize: 12),
          ),
          data: (entries) {
            if (entries.isEmpty) {
              return const Text(
                'No rankings yet.',
                style: TextStyle(color: AppTheme.mutedForeground, fontSize: 13),
              );
            }
            final top = entries.take(5).toList();
            final meOutside = entries
                .skip(5)
                .cast<Map<String, dynamic>>()
                .where((e) => e['is_me'] == true)
                .toList();

            return Column(children: [
              ...top.map((raw) => _MiniLeaderboardRow(
                    entry: raw as Map<String, dynamic>,
                  )),
              if (meOutside.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Text('•••',
                      style: TextStyle(
                          color: AppTheme.mutedForeground, fontSize: 12)),
                ),
                _MiniLeaderboardRow(entry: meOutside.first),
              ],
            ]);
          },
        ),
      ]),
    );
  }

  Widget _buildActions(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(
          16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: () => context.push(
              '/student/submissions/${widget.submissionId}/corrections'),
          icon: const Icon(Icons.fact_check_outlined, size: 19),
          label: const Text(
            'View Corrections',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.primary,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
    );
  }

  String _formatDate(String? iso) {
    if (iso == null) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      return '${months[dt.month - 1]} ${dt.day}, ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }
}

class _MiniLeaderboardRow extends StatelessWidget {
  final Map<String, dynamic> entry;
  const _MiniLeaderboardRow({required this.entry});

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
