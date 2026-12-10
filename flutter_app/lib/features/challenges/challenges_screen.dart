import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/active_challenge_banner.dart';
import '../../core/widgets/error_banner.dart';

// â”€â”€ Provider â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

final challengesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  final resp = await ref.read(dioProvider).get('/challenges/');
  return (resp.data as List<dynamic>)
      .map((e) => Map<String, dynamic>.from(e as Map))
      .toList();
});

// â”€â”€ Screen (role-aware) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€

class ChallengesScreen extends ConsumerStatefulWidget {
  const ChallengesScreen({super.key});

  @override
  ConsumerState<ChallengesScreen> createState() => _ChallengesScreenState();
}

class _ChallengesScreenState extends ConsumerState<ChallengesScreen> {
  String _filter = 'all'; // all | live | finished

  @override
  Widget build(BuildContext context) {
    final isTeacher = ref.watch(authStateProvider).user?.isTeacher ?? false;
    final async = ref.watch(challengesProvider);
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Column(children: [
            // â”€â”€ Gradient Header (Image 3) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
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
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      GestureDetector(
                        onTap: () {
                          if (context.canPop()) {
                            context.pop();
                          } else {
                            context.go(isTeacher
                                ? '/teacher/dashboard'
                                : '/student/dashboard');
                          }
                        },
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
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Live Challenges',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              Text(
                                isTeacher
                                    ? 'Launch & monitor quiz battles'
                                    : 'Compete live with your classmates',
                                style: const TextStyle(
                                    color: Colors.white70, fontSize: 12.5),
                              ),
                            ]),
                      ),
                      GestureDetector(
                        onTap: () => ref.invalidate(challengesProvider),
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(32),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.refresh_rounded,
                              color: Colors.white, size: 19),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    async.maybeWhen(
                      data: (list) {
                        final total = list.length;
                        final completedList = list
                            .where((c) => c['status'] == 'finished')
                            .toList();
                        final completedCount = completedList.length;
                        final avgPct = completedList.isEmpty
                            ? 0
                            : (completedList
                                        .map((c) =>
                                            (c['avg_score_pct'] as num?)
                                                ?.toInt() ??
                                            0)
                                        .reduce((a, b) => a + b) /
                                    completedList.length)
                                .round();

                        return Row(children: [
                          Expanded(
                            child: _HeaderStatBox(
                              value: '$total',
                              label: 'CHALLENGES',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _HeaderStatBox(
                              value: '$completedCount',
                              label: 'COMPLETED',
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _HeaderStatBox(
                              value: '$avgPct%',
                              label: 'AVG. SCORE',
                            ),
                          ),
                        ]);
                      },
                      orElse: () => const SizedBox.shrink(),
                    ),
                  ]),
            ),

            // â”€â”€ Body â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
            Expanded(
              child: async.when(
                loading: () => const LoadingCenter(),
                error: (e, _) => ErrorBanner(
                  message: 'Could not load challenges.',
                  onRetry: () => ref.invalidate(challengesProvider),
                ),
                data: (challenges) {
                  // Spotlight live/pending challenge
                  final liveSpotlight = challenges
                      .where((c) =>
                          c['status'] == 'active' || c['status'] == 'pending')
                      .firstOrNull;

                  final filtered = challenges.where((c) {
                    final st = c['status'] as String? ?? '';
                    if (_filter == 'live') {
                      return st == 'pending' || st == 'active';
                    }
                    if (_filter == 'finished') return st == 'finished';
                    return true;
                  }).toList();

                  return RefreshIndicator(
                    onRefresh: () => ref.refresh(challengesProvider.future),
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(
                          18, 16, 18, isTeacher ? 96 : 28),
                      children: [
                        if (liveSpotlight != null) ...[
                          ActiveChallengeBanner(
                            challenge: liveSpotlight,
                            isTeacher: isTeacher,
                            margin: EdgeInsets.zero,
                            onTap: () => _openChallenge(
                                liveSpotlight['id'].toString(), isTeacher),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // â”€â”€ Segmented Tab Bar â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(50),
                            boxShadow: AppTheme.softShadow,
                          ),
                          child: Row(children: [
                            _SegmentTab(
                              label: 'All',
                              selected: _filter == 'all',
                              onTap: () => setState(() => _filter = 'all'),
                            ),
                            _SegmentTab(
                              label: 'Live & open',
                              selected: _filter == 'live',
                              onTap: () => setState(() => _filter = 'live'),
                            ),
                            _SegmentTab(
                              label: 'Finished',
                              selected: _filter == 'finished',
                              onTap: () => setState(() => _filter = 'finished'),
                            ),
                          ]),
                        ),
                        const SizedBox(height: 14),

                        if (filtered.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 48),
                            child: Column(children: [
                              Container(
                                width: 68,
                                height: 68,
                                decoration: const BoxDecoration(
                                  color: AppTheme.secondary,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.bolt_rounded,
                                    size: 34, color: AppTheme.primary),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                isTeacher
                                    ? 'No challenges yet'
                                    : 'No challenges available',
                                style: const TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.bold,
                                  color: AppTheme.primaryDark,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                isTeacher
                                    ? 'Tap "+ New challenge" below to launch a live quiz battle.'
                                    : 'Your teacher will launch a live challenge soon!',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppTheme.mutedForeground,
                                  fontSize: 13,
                                ),
                              ),
                            ]),
                          )
                        else
                          ...filtered.map((c) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: _ChallengeListCard(
                                  data: c,
                                  isTeacher: isTeacher,
                                  onTap: () => _openChallenge(
                                      c['id'].toString(), isTeacher),
                                ),
                              )),
                      ],
                    ),
                  );
                },
              ),
            ),
          ]),

          // â”€â”€ Bottom Full-Width "+ New challenge" CTA (Teacher) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
          if (isTeacher)
            Positioned(
              left: 18,
              right: 18,
              bottom: 18,
              child: SafeArea(
                top: false,
                child: SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () async {
                      await context.push('/teacher/challenges/new');
                      ref.invalidate(challengesProvider);
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF1D6FE9),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(50),
                      ),
                      elevation: 6,
                    ),
                    icon: const Icon(Icons.add_rounded, size: 22),
                    label: const Text(
                      'New challenge',
                      style: TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _openChallenge(String id, bool isTeacher) async {
    if (isTeacher) {
      await context.push('/teacher/challenges/$id/monitor');
    } else {
      await context.push('/challenges/$id/duel');
    }
    ref.invalidate(challengesProvider);
  }
}

class _HeaderStatBox extends StatelessWidget {
  final String value;
  final String label;
  const _HeaderStatBox({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(34),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withAlpha(55)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _SegmentTab extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFFEFF6FF) : Colors.transparent,
            borderRadius: BorderRadius.circular(50),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppTheme.primary : AppTheme.mutedForeground,
              fontSize: 13,
              fontWeight: selected ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ChallengeListCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final bool isTeacher;
  final VoidCallback onTap;

  const _ChallengeListCard({
    required this.data,
    required this.isTeacher,
    required this.onTap,
  });

  String _relativeDate(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    try {
      final dt = DateTime.parse(iso).toLocal();
      final now = DateTime.now();
      final diff = now.difference(dt);
      if (diff.inMinutes < 15) return 'Now';
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        final h = dt.hour.toString().padLeft(2, '0');
        final m = dt.minute.toString().padLeft(2, '0');
        return 'Today, $h:$m';
      }
      if (diff.inDays == 1 ||
          (now.day - dt.day == 1 && now.month == dt.month)) {
        return 'Yesterday';
      }
      return '${dt.day}/${dt.month}';
    } catch (_) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = data['status'] as String? ?? 'pending';
    final quizTitle = data['quiz_title'] as String? ?? 'Quiz Challenge';
    final className = data['class_name'] as String? ?? '';
    final participantCount = (data['participant_count'] as num?)?.toInt() ?? 0;
    final questionCount = (data['question_count'] as num?)?.toInt() ?? 0;
    final duration = (data['duration_minutes'] as num?)?.toInt() ?? 10;
    final avgPct = (data['avg_score_pct'] as num?)?.toInt() ?? 0;
    final dateStr = _relativeDate(
        (data['finished_at'] ?? data['started_at'] ?? data['created_at'])
            ?.toString());

    final (badgeText, badgeColor, badgeBg) = switch (status) {
      'active'   => ('LIVE', const Color(0xFFEF4444), const Color(0xFFFEE2E2)),
      'pending'  => ('OPEN', const Color(0xFFD97706), const Color(0xFFFEF3C7)),
      'finished' => ('FINISHED', const Color(0xFF2563EB), const Color(0xFFDBEAFE)),
      _          => (status.toUpperCase(), AppTheme.mutedForeground, AppTheme.muted),
    };

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.softShadow,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: status == 'cancelled' ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              // Left circle badge (chart icon or avg score %)
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Color(0xFFEFF6FF),
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: status == 'finished'
                    ? Text(
                        '$avgPct%',
                        style: const TextStyle(
                          color: Color(0xFF1D6FE9),
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      )
                    : const Icon(Icons.bar_chart_rounded,
                        color: Color(0xFF1D6FE9), size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(50),
                        ),
                        child: Text(
                          badgeText,
                          style: TextStyle(
                            color: badgeColor,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (dateStr.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Text(
                          dateStr,
                          style: const TextStyle(
                            color: AppTheme.mutedForeground,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ]),
                    const SizedBox(height: 5),
                    Text(
                      quizTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.primaryDark,
                        fontSize: 15.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      className,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.mutedForeground,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(children: [
                      const Icon(Icons.people_outline_rounded,
                          size: 13.5, color: AppTheme.mutedForeground),
                      const SizedBox(width: 3),
                      Text('$participantCount',
                          style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.mutedForeground,
                              fontWeight: FontWeight.w600)),
                      const SizedBox(width: 10),
                      if (questionCount > 0) ...[
                        const Icon(Icons.help_outline_rounded,
                            size: 13.5, color: AppTheme.mutedForeground),
                        const SizedBox(width: 3),
                        Text('$questionCount Qs',
                            style: const TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.mutedForeground,
                                fontWeight: FontWeight.w600)),
                        const SizedBox(width: 10),
                      ],
                      const Icon(Icons.timer_outlined,
                          size: 13.5, color: AppTheme.mutedForeground),
                      const SizedBox(width: 3),
                      Text('$duration min',
                          style: const TextStyle(
                              fontSize: 11.5,
                              color: AppTheme.mutedForeground,
                              fontWeight: FontWeight.w600)),
                    ]),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: AppTheme.mutedForeground),
            ]),
          ),
        ),
      ),
    );
  }
}
