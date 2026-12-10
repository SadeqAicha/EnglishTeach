import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/token_storage.dart';
import '../../core/cache/app_cache.dart';
import '../../core/providers/badge_providers.dart';
import '../../core/theme/app_theme.dart';
import 'challenge_service.dart';
import 'challenges_screen.dart';
import '../shared/quiz_detail_screen.dart';

class ChallengeMonitorScreen extends ConsumerStatefulWidget {
  final String challengeId;
  const ChallengeMonitorScreen({super.key, required this.challengeId});

  @override
  ConsumerState<ChallengeMonitorScreen> createState() =>
      _ChallengeMonitorScreenState();
}

class _ChallengeMonitorScreenState
    extends ConsumerState<ChallengeMonitorScreen> {
  final ChallengeSocketService _socket = ChallengeSocketService();
  StreamSubscription<ChallengeEvent>? _sub;
  Timer? _pollTimer;
  Timer? _questionTimer;

  List<ParticipantStanding> _standings = [];
  String _status = 'pending'; // pending | active | finished | cancelled
  String _phase = 'lobby'; // lobby | question | reveal | standings | finished
  String _quizTitle = 'Live Challenge';
  String _className = '';
  String _quizId = '';
  String _classId = '';
  int _durationMinutes = 10;
  int _questionCount = 0;
  List<Map<String, dynamic>> _questionInsights = [];
  bool _replaying = false;

  QuestionEvent? _currentQuestion;
  QuestionRevealEvent? _currentReveal;
  int _timerSeconds = 0;
  int _questionTimeout = 20;
  int _answeredCount = 0;
  int _totalPlayers = 0;
  Set<String> _answeredIds = {};
  Map<String, int> _optionCounts = {};

  bool _loading = true;
  bool _acting = false;

  @override
  void initState() {
    super.initState();
    _fetchSnapshot();
    _connectSocket();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 6),
      (_) => _fetchSnapshot(),
    );
  }

  Future<void> _fetchSnapshot({bool force = false}) async {
    if (!mounted || (!force && (_status == 'finished' || _status == 'cancelled'))) return;
    try {
      final resp =
          await ref.read(dioProvider).get('/challenges/${widget.challengeId}/');
      final d = Map<String, dynamic>.from(resp.data as Map);
      final participants = (d['participants'] as List?) ?? [];
      final standings = participants
          .map((p) =>
              ParticipantStanding.fromJson(Map<String, dynamic>.from(p as Map)))
          .toList()
        ..sort((a, b) => b.score.compareTo(a.score));

      if (mounted) {
        final rawInsights = (d['question_insights'] as List?) ?? [];
        setState(() {
          _loading = false;
          _status = d['status'] as String? ?? _status;
          if (_status == 'finished') _phase = 'finished';
          _quizTitle = d['quiz_title'] as String? ?? _quizTitle;
          _className = d['class_name'] as String? ?? _className;
          _quizId = d['quiz_id']?.toString() ?? _quizId;
          _classId = d['class_id']?.toString() ?? _classId;
          _durationMinutes =
              (d['duration_minutes'] as num?)?.toInt() ?? _durationMinutes;
          _questionCount =
              (d['question_count'] as num?)?.toInt() ?? _questionCount;
          _questionInsights = rawInsights
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          _standings = standings;
          if (_totalPlayers == 0) _totalPlayers = standings.length;
        });
      }
    } catch (_) {
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  Future<void> _connectSocket() async {
    final token = await ref.read(tokenStorageProvider).getAccessToken();
    if (token == null) return;
    _socket.connect(widget.challengeId, token);
    _sub = _socket.events.listen(_handleEvent);
  }

  void _handleEvent(ChallengeEvent event) {
    if (!mounted) return;
    if (event is ChallengeStateEvent) {
      setState(() {
        _loading = false;
        _status = event.status;
        if (event.status == 'pending') _phase = 'lobby';
        if (event.status == 'finished') _phase = 'finished';
        if (event.quizTitle.isNotEmpty) _quizTitle = event.quizTitle;
        if (event.className.isNotEmpty) _className = event.className;
        if (event.questionCount > 0) _questionCount = event.questionCount;
        _standings = event.participants;
        _totalPlayers = event.participants.length;
      });
    } else if (event is StandingsEvent) {
      setState(() {
        _standings = event.participants;
        _totalPlayers = event.participants.length;
      });
    } else if (event is ScoreUpdateEvent) {
      setState(() {
        _standings = event.participants;
        _totalPlayers = event.participants.length;
      });
    } else if (event is QuestionEvent) {
      _startQuestionTimer(event.timeout);
      setState(() {
        _status = 'active';
        _phase = 'question';
        _currentQuestion = event;
        _currentReveal = null;
        _timerSeconds = event.timeout;
        _questionTimeout = event.timeout;
        _answeredCount = 0;
        _answeredIds = {};
        _optionCounts = {};
        _totalPlayers = _standings.length;
      });
    } else if (event is AnswerProgressEvent) {
      setState(() {
        _answeredCount = event.answeredCount;
        _totalPlayers = event.totalPlayers;
        _answeredIds = event.answeredIds;
        _optionCounts = event.optionCounts;
      });
    } else if (event is QuestionRevealEvent) {
      _questionTimer?.cancel();
      setState(() {
        _status = 'active';
        _phase = 'reveal';
        _currentReveal = event;
        _standings = event.participants;
      });
    } else if (event is GameOverEvent) {
      _questionTimer?.cancel();
      setState(() {
        _standings = event.participants;
        _status = 'finished';
        _phase = 'finished';
      });
      _fetchSnapshot(force: true); // fetch question_insights & correct_count
    } else if (event is ChallengeCancelledEvent) {
      _questionTimer?.cancel();
      setState(() => _status = 'cancelled');
    }
  }

  void _startQuestionTimer(int seconds) {
    _questionTimer?.cancel();
    _questionTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_timerSeconds <= 1) {
        t.cancel();
        setState(() => _timerSeconds = 0);
      } else {
        setState(() => _timerSeconds--);
      }
    });
  }

  void _startGame() => _socket.sendStartGame();
  void _revealNow() => _socket.sendRevealNow();
  void _nextQuestion() => _socket.sendNextQuestion();

  Future<void> _endGameEarly() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('End Challenge Now?'),
        content: const Text(
          'This will finish the challenge for all students and show the final podium.',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep Running')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('End & Show Podium')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _acting = true);
    try {
      await ref
          .read(dioProvider)
          .post('/challenges/${widget.challengeId}/finish/');
      _socket.sendEndGame();
      if (mounted) {
        setState(() {
          _status = 'finished';
          _phase = 'finished';
        });
      }
    } on DioException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.response?.data['detail'] ?? 'Error')),
        );
      }
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Cancel Challenge?'),
        content: const Text('All connected students will be disconnected.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('No')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Yes, Cancel'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _acting = true);
    try {
      await ref
          .read(dioProvider)
          .post('/challenges/${widget.challengeId}/cancel/');
      // Invalidate all challenge-related providers so UI updates everywhere
      ref.invalidate(activeChallengesProvider);
      ref.invalidate(activeChallengeProvider);
      ref.invalidate(challengesProvider);
      triggerContentRefresh(ref);
      AppCache.removePrefix('teacher_class_');
      AppCache.removePrefix('student_class_');
      if (mounted) _goBack();
    } on DioException catch (e) {
      if (mounted) {
        setState(() => _acting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.response?.data['detail'] ?? 'Error')),
        );
      }
    }
  }

  Future<void> _replayWithClass() async {
    if (_quizId.isEmpty || _classId.isEmpty || _replaying) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Replay with class?'),
        content: Text(
          'Launch a new live challenge with ${_className.isNotEmpty ? _className : "this class"} using "$_quizTitle"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Replay'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _replaying = true);
    try {
      final resp = await ref.read(dioProvider).post('/challenges/', data: {
        'quiz_id':          _quizId,
        'class_id':         _classId,
        'duration_minutes': _durationMinutes,
      });
      final newId = resp.data['id'].toString();
      if (mounted) {
        context.pushReplacement('/teacher/challenges/$newId/monitor');
      }
    } on DioException catch (e) {
      if (mounted) {
        setState(() => _replaying = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.response?.data['detail'] ?? 'Replay failed')),
        );
      }
    }
  }

  void _goBack() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/teacher/challenges');
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _questionTimer?.cancel();
    _sub?.cancel();
    _socket.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final isPending = _phase == 'lobby' && _status == 'pending';
    final isQuestion = _phase == 'question';
    final isReveal = _phase == 'reveal';
    final isStandings = _phase == 'standings';
    final isFinished = _phase == 'finished' || _status == 'finished';

    final (statusColor, statusLabel) = switch (_phase) {
      'lobby'    => (const Color(0xFFF59E0B), 'LOBBY OPEN'),
      'question' => (AppTheme.success, 'QUESTION LIVE'),
      'reveal'   => (const Color(0xFF38BDF8), 'SOLUTION REVEAL'),
      'finished' => (Colors.white, 'FINISHED'),
      _          => (Colors.white70, _status.toUpperCase()),
    };

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Gradient Header ───────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(18, topPad + 12, 18, 20),
          decoration: BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(30),
              bottomRight: Radius.circular(30),
            ),
            boxShadow: AppTheme.elevatedShadow,
          ),
          child: (isQuestion || isReveal || isStandings)
              ? _buildLiveQuestionHeader(isQuestion)
              : Column(children: [
            Row(children: [
              GestureDetector(
                onTap: _goBack,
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
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _quizTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_className.isNotEmpty)
                        Text(
                          _className,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12.5),
                        ),
                    ]),
              ),
              if (!isFinished)
                GestureDetector(
                  onTap: _acting
                      ? null
                      : (_status == 'active' ? _endGameEarly : _cancel),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(32),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withAlpha(50)),
                    ),
                    child: Text(
                      _status == 'active' ? 'End Now' : 'Cancel',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 14),
            if (isFinished)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _HeaderPillChip(
                      icon: Icons.check_circle_outline_rounded,
                      label: 'Finished'),
                  _HeaderPillChip(
                      icon: Icons.people_outline_rounded,
                      label: '${_standings.length} players'),
                  if (_questionCount > 0)
                    _HeaderPillChip(
                        icon: Icons.help_outline_rounded,
                        label: '$_questionCount Qs'),
                  _HeaderPillChip(
                      icon: Icons.timer_outlined,
                      label: '$_durationMinutes min'),
                ],
              )
            else
              Row(children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(32),
                    borderRadius: BorderRadius.circular(50),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ]),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded,
                      color: Colors.white, size: 20),
                  onPressed: _fetchSnapshot,
                  tooltip: 'Refresh',
                  visualDensity: VisualDensity.compact,
                ),
              ]),
          ]),
        ),

        // ── Body ──────────────────────────────────────────────────────────
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : isFinished
                  ? _buildFinishedBody()
                  : isPending
                      ? _buildLobbyBody()
                      : _buildLiveQuestionBody(isQuestion, isReveal, isStandings),
        ),
      ]),
    );
  }
  Widget _buildLiveQuestionHeader(bool isQuestion) {
    final idx = isQuestion
        ? (_currentQuestion?.index ?? 0)
        : (_currentReveal?.index ?? 0);
    final total = isQuestion
        ? (_currentQuestion?.total ?? _questionCount)
        : (_currentReveal?.total ?? _questionCount);

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Question ${idx + 1} / $total',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.3,
                  ),
                ),
                Text(
                  '$_quizTitle · ${isQuestion ? 'Live' : 'Solution'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ]),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: isQuestion
                ? const Color(0xFFEF4444)
                : const Color(0xFF22C55E),
            borderRadius: BorderRadius.circular(50),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
            Text(
              isQuestion ? 'LIVE' : 'SOLUTION',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
              ),
            ),
          ]),
        ),
      ]),
      if (total > 0) ...[
        const SizedBox(height: 14),
        Row(
          children: List.generate(total, (i) {
            final filled = i <= idx;
            return Expanded(
              child: Container(
                height: 5,
                margin: EdgeInsets.only(right: i < total - 1 ? 5 : 0),
                decoration: BoxDecoration(
                  color: filled ? Colors.white : Colors.white.withAlpha(45),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            );
          }),
        ),
      ],
    ]);
  }

  Widget _buildLiveQuestionBody(
      bool isQuestion, bool isReveal, bool isStandings) {
    final prompt = isQuestion
        ? (_currentQuestion?.prompt ?? '')
        : (_currentReveal?.prompt ?? '');
    final options = isQuestion
        ? _currentQuestion?.options
        : _currentReveal?.options;
    final questionType = isQuestion
        ? (_currentQuestion?.questionType ?? 'multiple_choice')
        : (_currentReveal?.questionType ?? 'multiple_choice');
    final correctAnswer = isReveal ? _currentReveal?.correctAnswer : null;
    final results = isReveal ? _currentReveal?.results : null;

    final totalPlayers = _totalPlayers > 0 ? _totalPlayers : _standings.length;
    final answeredStandings =
        _standings.where((p) => _answeredIds.contains(p.studentId)).toList();

    final rev = _currentReveal;
    final isLastQuestion =
        rev != null && (rev.index + 1 >= rev.total);

    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(children: [
            // ── Question Card with Live % Bars & Timer Ring ───────────────
            _TeacherQuestionCard(
              prompt: prompt,
              options: options,
              questionType: questionType,
              correctAnswer: correctAnswer,
              timerSeconds: isQuestion ? _timerSeconds : 0,
              questionTimeout: _questionTimeout,
              optionCounts: _optionCounts,
              results: results,
            ),
            const SizedBox(height: 14),

            // ── "X / Y answered" Bar with Overlapping Avatars ─────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: AppTheme.softShadow,
              ),
              child: Row(children: [
                const Icon(Icons.people_outline_rounded,
                    color: AppTheme.primary, size: 20),
                const SizedBox(width: 10),
                Text(
                  '$_answeredCount / $totalPlayers answered',
                  style: const TextStyle(
                    color: AppTheme.primaryDark,
                    fontWeight: FontWeight.bold,
                    fontSize: 14.5,
                  ),
                ),
                const Spacer(),
                if (answeredStandings.isNotEmpty)
                  SizedBox(
                    height: 28,
                    width: (answeredStandings.take(5).length * 20.0) + 10,
                    child: Stack(
                      children: List.generate(
                        answeredStandings.take(5).length,
                        (idx) {
                          final p = answeredStandings[idx];
                          return Positioned(
                            left: idx * 20.0,
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1D6FE9),
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 1.5),
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                p.initials,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
              ]),
            ),

            // ── Animated Leaderboard directly below Solution on Reveal ────
            if (isReveal && rev != null) ...[
              const SizedBox(height: 14),
              TweenAnimationBuilder<double>(
                key: ValueKey('lb_${rev.questionId}'),
                tween: Tween(begin: 0.0, end: 1.0),
                duration: const Duration(milliseconds: 420),
                curve: Curves.easeOutCubic,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(
                    offset: Offset(0, 22 * (1 - t)),
                    child: child,
                  ),
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: AppTheme.softShadow,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.bar_chart_rounded,
                            size: 20, color: Color(0xFF1D6FE9)),
                        const SizedBox(width: 8),
                        Text(
                          'Standings after question ${rev.index + 1}',
                          style: const TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ]),
                      const SizedBox(height: 14),
                      ...List.generate(_standings.length, (i) {
                        final p = _standings[i];
                        final isFirst = i == 0;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 11),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF3F6FA),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Row(children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: isFirst
                                    ? const Color(0xFFFACC15)
                                    : const Color(0xFFDCEAFE),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '${i + 1}',
                                style: const TextStyle(
                                  color: AppTheme.primaryDark,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            CircleAvatar(
                              radius: 16,
                              backgroundColor: const Color(0xFFDCEAFE),
                              child: Text(
                                p.initials,
                                style: const TextStyle(
                                  color: Color(0xFF1D6FE9),
                                  fontWeight: FontWeight.bold,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                p.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.primaryDark,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                ),
                              ),
                            ),
                            RichText(
                              text: TextSpan(children: [
                                TextSpan(
                                  text: '${p.score}',
                                  style: const TextStyle(
                                    color: Color(0xFF1D6FE9),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                                const TextSpan(
                                  text: ' pts',
                                  style: TextStyle(
                                    color: AppTheme.mutedForeground,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ]),
                            ),
                          ]),
                        );
                      }),
                    ],
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),

      // ── Sticky Bottom Bar ("Close & reveal" -> "Next question") ─────────
      Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: SafeArea(
          top: false,
          child: Row(children: [
            GestureDetector(
              onTap: _acting ? null : _endGameEarly,
              child: Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: Color(0xFFFEE2E2),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.stop_rounded,
                    color: Color(0xFFEF4444), size: 22),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: isQuestion ? _revealNow : _nextQuestion,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1D6FE9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(50),
                    ),
                  ),
                  icon: Icon(
                    isQuestion
                        ? Icons.close_rounded
                        : (isLastQuestion
                            ? Icons.emoji_events_rounded
                            : Icons.skip_next_rounded),
                    size: 20,
                  ),
                  label: Text(
                    isQuestion
                        ? 'Close & reveal'
                        : (isLastQuestion
                            ? 'Show Final Podium'
                            : 'Next question'),
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _buildLobbyBody() {
    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: AppTheme.softShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const Text(
                      'Students in lobby',
                      style: TextStyle(
                        color: AppTheme.primaryDark,
                        fontSize: 16.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_standings.length}',
                      style: const TextStyle(
                        color: Color(0xFF1D6FE9),
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: _standings.isEmpty ? 0.08 : 1.0,
                      minHeight: 6,
                      backgroundColor: const Color(0xFFEFF6FF),
                      color: const Color(0xFF1D6FE9),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (_standings.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Column(children: [
                          Icon(Icons.hourglass_top_rounded,
                              size: 40, color: AppTheme.emptyIcon),
                          SizedBox(height: 10),
                          Text(
                            'Waiting for students to join…',
                            style: TextStyle(
                                color: AppTheme.mutedForeground, fontSize: 13),
                          ),
                        ]),
                      ),
                    )
                  else
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _standings.length,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 3,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 0.92,
                      ),
                      itemBuilder: (_, i) {
                        final p = _standings[i];
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEBF3FE),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  CircleAvatar(
                                    radius: 22,
                                    backgroundColor: const Color(0xFF1D6FE9),
                                    child: Text(
                                      p.initials,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  Positioned(
                                    right: -2,
                                    bottom: -2,
                                    child: Container(
                                      width: 16,
                                      height: 16,
                                      decoration: BoxDecoration(
                                        color: AppTheme.scoreHigh,
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                            color: Colors.white, width: 1.5),
                                      ),
                                      child: const Icon(Icons.check_rounded,
                                          color: Colors.white, size: 10),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                p.displayName.split(' ').first,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.primaryDark,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              const Text(
                                'Ready',
                                style: TextStyle(
                                  color: AppTheme.mutedForeground,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              '${_questionCount > 0 ? '$_questionCount questions · ' : ''}$_durationMinutes min · students see results after each question',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppTheme.mutedForeground,
                fontSize: 12,
              ),
            ),
          ]),
        ),
      ),

      // ── Sticky Green Start Button (Image 3) ─────────────────────────────
      Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
        color: Colors.transparent,
        child: SafeArea(
          top: false,
          child: SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton.icon(
              onPressed: _standings.isEmpty ? null : _startGame,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.scoreHigh,
                disabledBackgroundColor: const Color(0xFFCBD5E1),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(50),
                ),
              ),
              icon: const Icon(Icons.play_arrow_rounded, size: 24),
              label: Text(
                _standings.isEmpty
                    ? 'Waiting for students…'
                    : 'Start with ${_standings.length} student${_standings.length == 1 ? '' : 's'}',
                style: const TextStyle(
                    fontSize: 15.5, fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  void _showQuestionInsightDialog(Map<String, dynamic> ins) {
    final label = ins['label']?.toString() ?? 'Question';
    final pct = (ins['pct'] as num?)?.toInt() ?? 0;
    final prompt = ins['prompt']?.toString() ?? '';
    final correctAnswer = ins['correct_answer']?.toString() ?? '';
    final correctCount = (ins['correct_count'] as num?)?.toInt() ?? 0;
    final totalCount = (ins['total_count'] as num?)?.toInt() ?? 0;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFFEFF6FF),
              borderRadius: BorderRadius.circular(50),
            ),
            child: Text(
              label,
              style: const TextStyle(
                color: Color(0xFF1D6FE9),
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '$pct% ($correctCount/$totalCount)',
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

  Widget _buildFinishedBody() {
    final zeroStudent =
        _standings.where((p) => p.score == 0).firstOrNull;

    return Column(children: [
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
          child: Column(children: [
            // ── Podium Card (Image 1) ─────────────────────────────────────
            if (_standings.isNotEmpty) ...[
              _MonitorPodiumCard(standings: _standings),
              const SizedBox(height: 16),
            ],

            // ── Leaderboard Card ──────────────────────────────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(22),
                boxShadow: AppTheme.softShadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Leaderboard',
                    style: TextStyle(
                      color: AppTheme.primaryDark,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...List.generate(_standings.length, (i) {
                    final p = _standings[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3F6FA),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(children: [
                        SizedBox(
                          width: 22,
                          child: Text(
                            '${i + 1}',
                            style: const TextStyle(
                              color: AppTheme.mutedForeground,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        CircleAvatar(
                          radius: 17,
                          backgroundColor: const Color(0xFFDCEAFE),
                          child: Text(
                            p.initials,
                            style: const TextStyle(
                              color: Color(0xFF1D6FE9),
                              fontWeight: FontWeight.bold,
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.primaryDark,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              if (_questionCount > 0)
                                Text(
                                  '${p.correctCount}/$_questionCount correct',
                                  style: const TextStyle(
                                    color: AppTheme.mutedForeground,
                                    fontSize: 11.5,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        RichText(
                          text: TextSpan(children: [
                            TextSpan(
                              text: '${p.score}',
                              style: const TextStyle(
                                color: Color(0xFF1D6FE9),
                                fontWeight: FontWeight.w800,
                                fontSize: 15.5,
                              ),
                            ),
                            const TextSpan(
                              text: ' pts',
                              style: TextStyle(
                                color: AppTheme.mutedForeground,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ]),
                        ),
                      ]),
                    );
                  }),
                  if (zeroStudent != null) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFE0ECFF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '💡 ${zeroStudent.displayName.split(' ').first} scored 0 — they may have joined late or need support.',
                        style: const TextStyle(
                          color: Color(0xFF1E40AF),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),

            // ── Quiz Reference Card ───────────────────────────────────────
            if (_quizId.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: AppTheme.softShadow,
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute(
                        builder: (_) => QuizDetailScreen(quizId: _quizId, isTeacher: true),
                      ),
                    ),                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                      child: Row(children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: const BoxDecoration(
                            color: Color(0xFFEFF6FF),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.quiz_outlined,
                              color: Color(0xFF1D6FE9), size: 19),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Quiz reference',
                                style: TextStyle(
                                  color: AppTheme.mutedForeground,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                _quizTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.primaryDark,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.arrow_forward_ios_rounded,
                            size: 15, color: AppTheme.primary),
                      ]),
                    ),
                  ),
                ),
              ),
            ],

            // ── Question Insights Card ────────────────────────────────────
            if (_questionInsights.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: AppTheme.softShadow,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Question insights',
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
                      height: 114,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: _questionInsights.map((ins) {
                          final pct = (ins['pct'] as num?)?.toInt() ?? 0;
                          final label = ins['label']?.toString() ?? '';
                          final barColor = pct >= 70
                              ? AppTheme.scoreHigh
                              : pct >= 40
                                  ? const Color(0xFFF59E0B)
                                  : AppTheme.destructive;
                          return Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _showQuestionInsightDialog(ins),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: Container(
                                        width: 16,
                                        height:
                                            (pct / 100 * 64).clamp(6.0, 64.0),
                                        decoration: BoxDecoration(
                                          color: barColor,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '$pct%',
                                    style: const TextStyle(
                                      color: AppTheme.primaryDark,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    label,
                                    style: const TextStyle(
                                      color: AppTheme.mutedForeground,
                                      fontSize: 10,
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
            ],
          ]),
        ),
      ),

      // ── Sticky Bottom Bar ("Replay with class") ─────────────────────────
      Container(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppTheme.border)),
        ),
        child: SafeArea(
          top: false,
          child: Row(children: [
            GestureDetector(
              onTap: _goBack,
              child: Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: Color(0xFFEFF6FF),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back_rounded,
                    color: Color(0xFF1D6FE9), size: 20),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: _replaying ? null : _replayWithClass,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF1D6FE9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(50),
                    ),
                  ),
                  icon: _replaying
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.refresh_rounded, size: 19),
                  label: const Text(
                    'Replay with class',
                    style:
                        TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _HeaderPillChip extends StatelessWidget {
  final IconData icon;
  final String label;
  const _HeaderPillChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(32),
        borderRadius: BorderRadius.circular(50),
        border: Border.all(color: Colors.white.withAlpha(55)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: Colors.white),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ]),
    );
  }
}

class _MonitorPodiumCard extends StatelessWidget {
  final List<ParticipantStanding> standings;
  const _MonitorPodiumCard({required this.standings});

  @override
  Widget build(BuildContext context) {
    final first = standings.isNotEmpty ? standings[0] : null;
    final second = standings.length > 1 ? standings[1] : null;
    final third = standings.length > 2 ? standings[2] : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 0),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (second != null) ...[
            _MonitorPodiumBar(
              rank: 2,
              standing: second,
              height: 76,
              barColor: const Color(0xFFCBD5E1),
              avatarBg: const Color(0xFFCBD5E1),
            ),
            const SizedBox(width: 12),
          ],
          if (first != null)
            _MonitorPodiumBar(
              rank: 1,
              standing: first,
              height: 108,
              barColor: const Color(0xFFFACC15),
              avatarBg: const Color(0xFFFACC15),
              showCrown: true,
            ),
          if (third != null) ...[
            const SizedBox(width: 12),
            _MonitorPodiumBar(
              rank: 3,
              standing: third,
              height: 58,
              barColor: const Color(0xFFE9C48A),
              avatarBg: const Color(0xFFE9C48A),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonitorPodiumBar extends StatelessWidget {
  final int rank;
  final ParticipantStanding standing;
  final double height;
  final Color barColor;
  final Color avatarBg;
  final bool showCrown;

  const _MonitorPodiumBar({
    required this.rank,
    required this.standing,
    required this.height,
    required this.barColor,
    required this.avatarBg,
    this.showCrown = false,
  });

  @override
  Widget build(BuildContext context) {
    final ringColor =
        rank == 1 ? const Color(0xFF1D6FE9) : Colors.white;
    return SizedBox(
      width: 84,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showCrown)
            const Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Text('👑', style: TextStyle(fontSize: 20)),
            ),
          Container(
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: ringColor, width: 2.2),
              boxShadow: AppTheme.softShadow,
            ),
            child: CircleAvatar(
              radius: 21,
              backgroundColor: avatarBg,
              child: Text(
                standing.initials,
                style: const TextStyle(
                  color: AppTheme.primaryDark,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.5,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            standing.displayName.split(' ').first,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13.5,
              color: AppTheme.primaryDark,
            ),
          ),
          Text(
            '${standing.score} pts',
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: AppTheme.mutedForeground,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            height: height,
            width: 84,
            decoration: BoxDecoration(
              color: barColor,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            alignment: Alignment.center,
            child: Text(
              '$rank',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: AppTheme.primaryDark,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TeacherQuestionCard extends StatelessWidget {
  final String prompt;
  final List<String>? options;
  final String questionType;
  final String? correctAnswer;
  final int? timerSeconds;
  final int questionTimeout;
  final Map<String, int> optionCounts;
  final Map<String, StudentRevealResult>? results;

  const _TeacherQuestionCard({
    required this.prompt,
    required this.options,
    required this.questionType,
    required this.correctAnswer,
    this.timerSeconds,
    this.questionTimeout = 20,
    this.optionCounts = const {},
    this.results,
  });

  @override
  Widget build(BuildContext context) {
    final List<String> displayOptions = questionType == 'true_false'
        ? const ['True', 'False']
        : (options ?? []);

    // Show live distribution bars during both Question (from optionCounts) and Reveal (from results)
    final bool hasResults = results != null && results!.isNotEmpty;
    final int totalResponses = hasResults
        ? results!.length
        : optionCounts.values.fold(0, (a, b) => a + b);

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
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Text(
                prompt,
                style: const TextStyle(
                  color: AppTheme.primaryDark,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  height: 1.35,
                ),
              ),
            ),
            if (timerSeconds != null) ...[
              const SizedBox(width: 12),
              SizedBox(
                width: 48,
                height: 48,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CircularProgressIndicator(
                      value: questionTimeout > 0
                          ? (timerSeconds! / questionTimeout).clamp(0.0, 1.0)
                          : 0.0,
                      strokeWidth: 4.5,
                      backgroundColor: const Color(0xFFEFF6FF),
                      color: timerSeconds! <= 5
                          ? AppTheme.destructive
                          : const Color(0xFF1D6FE9),
                    ),
                    Text(
                      '$timerSeconds',
                      style: TextStyle(
                        color: timerSeconds! <= 5
                            ? AppTheme.destructive
                            : AppTheme.primaryDark,
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ]),
          if (displayOptions.isNotEmpty) ...[
            const SizedBox(height: 18),
            ...List.generate(displayOptions.length, (i) {
              final opt = displayOptions[i];
              final isCorrect = correctAnswer != null &&
                  opt.trim().toLowerCase() ==
                      correctAnswer!.trim().toLowerCase();
              final letter = questionType == 'true_false'
                  ? opt[0]
                  : String.fromCharCode(65 + i);

              final int count = hasResults
                  ? results!.values
                      .where((r) =>
                          r.studentAnswer.trim().toLowerCase() ==
                          opt.trim().toLowerCase())
                      .length
                  : (optionCounts[opt.trim().toLowerCase()] ?? 0);
              final double ratio = totalResponses > 0
                  ? (count / totalResponses).clamp(0.0, 1.0)
                  : 0.0;

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F6FA),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isCorrect ? AppTheme.scoreHigh : Colors.transparent,
                    width: isCorrect ? 1.5 : 0,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Stack(
                    children: [
                      if (ratio > 0)
                        Positioned.fill(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: ratio,
                            child: Container(
                              color: isCorrect
                                  ? AppTheme.successSoft
                                  : const Color(0xFFDCEAFE),
                            ),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 11),
                        child: Row(children: [
                          Container(
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: isCorrect
                                  ? AppTheme.scoreHigh
                                  : Colors.white,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              letter,
                              style: TextStyle(
                                color: isCorrect
                                    ? Colors.white
                                    : AppTheme.primaryDark,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              opt,
                              style: TextStyle(
                                color: AppTheme.primaryDark,
                                fontSize: 14.5,
                                fontWeight: isCorrect
                                    ? FontWeight.bold
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            totalResponses > 0
                                ? '${(ratio * 100).round()}% ($count)'
                                : '$count',
                            style: TextStyle(
                              color: isCorrect
                                  ? AppTheme.scoreHigh
                                  : AppTheme.mutedForeground,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          if (isCorrect) ...[
                            const SizedBox(width: 6),
                            const Icon(Icons.check_circle_rounded,
                                color: AppTheme.scoreHigh, size: 18),
                          ],
                        ]),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ] else if (correctAnswer != null) ...[
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.successSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.scoreHigh),
              ),
              child: Row(children: [
                const Icon(Icons.check_circle_rounded,
                    color: AppTheme.scoreHigh, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Answer: $correctAnswer',
                    style: const TextStyle(
                      color: AppTheme.scoreHigh,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

// ignore: unused_element
class _MonitorPillRow extends StatelessWidget {
  final int rank;
  final ParticipantStanding standing;
  final bool isPending;
  final StudentRevealResult? revealResult;

  const _MonitorPillRow({
    required this.rank,
    required this.standing,
    required this.isPending,
    // ignore: unused_element_parameter
    this.revealResult,
  });

  @override
  Widget build(BuildContext context) {
    final badgeBg = switch (rank) {
      1 => const Color(0xFFEAB308),
      2 => const Color(0xFFCBD5E1),
      3 => const Color(0xFFE9C48A),
      _ => const Color(0xFFE2E8F0),
    };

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
          decoration: BoxDecoration(color: badgeBg, shape: BoxShape.circle),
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
                standing.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.primaryDark,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (revealResult != null)
                Text(
                  revealResult!.isCorrect
                      ? '+${revealResult!.pointsEarned} pts ✓'
                      : 'Wrong ✗',
                  style: TextStyle(
                    color: revealResult!.isCorrect
                        ? AppTheme.scoreHigh
                        : AppTheme.destructive,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: AppTheme.secondary,
            borderRadius: BorderRadius.circular(50),
          ),
          child: Text(
            isPending ? 'Ready' : '${standing.score} pts',
            style: const TextStyle(
              color: AppTheme.primaryDark,
              fontWeight: FontWeight.bold,
              fontSize: 12.5,
            ),
          ),
        ),
      ]),
    );
  }
}

