import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/auth/token_storage.dart';
import '../../core/theme/app_theme.dart';
import 'challenge_service.dart';
import '../shared/quiz_detail_screen.dart';

// ── Local state ───────────────────────────────────────────────────────────────

class _DuelState {
  final String phase; // lobby | question | reveal | game_over | cancelled
  final String quizId;
  final String quizTitle;
  final String className;
  final int questionCount;
  final QuestionEvent? currentQuestion;
  final QuestionRevealEvent? currentReveal;
  final String? selectedAnswer;
  final bool answered;
  final int answeredCount;
  final int totalPlayers;
  final int myScore;
  final List<ParticipantStanding> standings;
  final int timerSeconds;

  const _DuelState({
    this.phase = 'lobby',
    this.quizId = '',
    this.quizTitle = 'Live Challenge',
    this.className = '',
    this.questionCount = 0,
    this.currentQuestion,
    this.currentReveal,
    this.selectedAnswer,
    this.answered = false,
    this.answeredCount = 0,
    this.totalPlayers = 0,
    this.myScore = 0,
    this.standings = const [],
    this.timerSeconds = 0,
  });

  _DuelState copyWith({
    String? phase,
    String? quizId,
    String? quizTitle,
    String? className,
    int? questionCount,
    QuestionEvent? currentQuestion,
    QuestionRevealEvent? currentReveal,
    String? selectedAnswer,
    bool clearSelection = false,
    bool? answered,
    int? answeredCount,
    int? totalPlayers,
    int? myScore,
    List<ParticipantStanding>? standings,
    int? timerSeconds,
  }) =>
      _DuelState(
        phase:           phase ?? this.phase,
        quizId:          quizId ?? this.quizId,
        quizTitle:       quizTitle ?? this.quizTitle,
        className:       className ?? this.className,
        questionCount:   questionCount ?? this.questionCount,
        currentQuestion: currentQuestion ?? this.currentQuestion,
        currentReveal:   currentReveal ?? this.currentReveal,
        selectedAnswer:  clearSelection ? null : (selectedAnswer ?? this.selectedAnswer),
        answered:        answered ?? this.answered,
        answeredCount:   answeredCount ?? this.answeredCount,
        totalPlayers:    totalPlayers ?? this.totalPlayers,
        myScore:         myScore ?? this.myScore,
        standings:       standings ?? this.standings,
        timerSeconds:    timerSeconds ?? this.timerSeconds,
      );
}

// ── Screen ────────────────────────────────────────────────────────────────────

class ChallengeDuelScreen extends ConsumerStatefulWidget {
  final String challengeId;
  const ChallengeDuelScreen({super.key, required this.challengeId});

  @override
  ConsumerState<ChallengeDuelScreen> createState() =>
      _ChallengeDuelScreenState();
}

class _ChallengeDuelScreenState extends ConsumerState<ChallengeDuelScreen> {
  final ChallengeSocketService _socket = ChallengeSocketService();
  StreamSubscription<ChallengeEvent>? _sub;
  Timer? _timer;
  Timer? _pollTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;

  _DuelState _state = const _DuelState();

  @override
  void initState() {
    super.initState();
    _fetchStandings();
    _connectSocket();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _fetchStandings(),
    );
  }

  Future<void> _fetchStandings() async {
    if (!mounted || _state.phase != 'lobby') return;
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
        setState(() {
          _state = _state.copyWith(
            quizId: d['quiz_id']?.toString() ?? _state.quizId,
            quizTitle: d['quiz_title'] as String? ?? _state.quizTitle,
            className: d['class_name'] as String? ?? _state.className,
            questionCount: (d['question_count'] as num?)?.toInt() ?? _state.questionCount,
            standings: standings,
          );
        });
      }
    } catch (_) {}
  }

  Future<void> _connectSocket() async {
    final token = await ref.read(tokenStorageProvider).getAccessToken();
    if (token == null || _disposed) return;
    _socket.connect(widget.challengeId, token);
    _sub?.cancel();
    _sub = _socket.events.listen(_handleEvent);
  }

  void _handleEvent(ChallengeEvent event) {
    if (!mounted) return;
    final myId = ref.read(authStateProvider).user?.id ?? '';

    if (event is ChallengeStateEvent) {
      final me = event.participants.where((p) => p.studentId == myId).firstOrNull;
      setState(() {
        _state = _state.copyWith(
          quizId: event.quizId.isNotEmpty ? event.quizId : null,
          quizTitle: event.quizTitle.isNotEmpty ? event.quizTitle : null,
          className: event.className.isNotEmpty ? event.className : null,
          questionCount: event.questionCount > 0 ? event.questionCount : null,
          standings: event.participants,
          myScore: me?.score ?? _state.myScore,
        );
      });
    } else if (event is StandingsEvent) {
      setState(() => _state = _state.copyWith(standings: event.participants));
    } else if (event is ScoreUpdateEvent) {
      setState(() => _state = _state.copyWith(standings: event.participants));
    } else if (event is QuestionEvent) {
      _startTimer(event.timeout);
      setState(() {
        _state = _state.copyWith(
          phase:           'question',
          currentQuestion: event,
          answered:        false,
          answeredCount:   0,
          totalPlayers:    _state.standings.length,
          clearSelection:  true,
          timerSeconds:    event.timeout,
        );
      });
    } else if (event is AnswerReceivedEvent) {
      _timer?.cancel();
      setState(() {
        _state = _state.copyWith(
          answered:      true,
          answeredCount: event.answeredCount,
          totalPlayers:  event.totalPlayers,
        );
      });
    } else if (event is AnswerProgressEvent) {
      setState(() {
        _state = _state.copyWith(
          answeredCount: event.answeredCount,
          totalPlayers:  event.totalPlayers,
        );
      });
    } else if (event is QuestionRevealEvent) {
      _timer?.cancel();
      final me = event.participants.where((p) => p.studentId == myId).firstOrNull;
      setState(() {
        _state = _state.copyWith(
          phase:         'reveal',
          currentReveal: event,
          standings:     event.participants,
          myScore:       me?.score ?? _state.myScore,
        );
      });
    } else if (event is GameOverEvent) {
      _timer?.cancel();
      setState(() {
        _state = _state.copyWith(
          phase:     'game_over',
          standings: event.participants,
        );
      });
    } else if (event is ChallengeCancelledEvent) {
      _timer?.cancel();
      setState(() => _state = _state.copyWith(phase: 'cancelled'));
    } else if (event is ConnectionClosedEvent) {
      if (!_disposed &&
          _state.phase != 'game_over' &&
          _state.phase != 'cancelled' &&
          event.closeCode != 4001 &&
          event.closeCode != 4002 &&
          event.closeCode != 4003 &&
          event.closeCode != 4004) {
        _reconnectTimer?.cancel();
        _reconnectTimer = Timer(const Duration(milliseconds: 1500), _connectSocket);
      }
    } else if (event is ErrorEvent) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(event.message),
          backgroundColor: AppTheme.destructive,
        ),
      );
    }
  }

  void _startTimer(int seconds) {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final remaining = _state.timerSeconds - 1;
      if (remaining <= 0) {
        t.cancel();
        setState(() => _state = _state.copyWith(timerSeconds: 0));
        if (!_state.answered) _submitAnswer('');
      } else {
        setState(() => _state = _state.copyWith(timerSeconds: remaining));
      }
    });
  }

  void _submitAnswer(String answer) {
    if (_state.answered || _state.currentQuestion == null) return;
    _socket.sendAnswer(
      questionId: _state.currentQuestion!.questionId,
      answer:     answer,
    );
    setState(() {
      _state = _state.copyWith(
        answered:       true,
        selectedAnswer: answer,
      );
    });
  }

  Future<void> _confirmLeave(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text('Leave challenge?'),
        content: const Text('You can rejoin before it finishes.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Stay')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Leave')),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _exitToChallenges();
    }
  }

  void _exitToChallenges() {
    _timer?.cancel();
    _pollTimer?.cancel();
    _sub?.cancel();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/student/challenges');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _pollTimer?.cancel();
    _reconnectTimer?.cancel();
    _sub?.cancel();
    _socket.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final myId = ref.read(authStateProvider).user?.id ?? '';

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        child: switch (_state.phase) {
          'lobby' => _LobbyView(
              key: const ValueKey('lobby'),
              quizTitle: _state.quizTitle,
              className: _state.className,
              questionCount: _state.questionCount,
              standings: _state.standings,
              myId: myId,
              onLeave: () => _confirmLeave(context),
            ),
          'question' => _QuestionView(
              key: ValueKey('q_${_state.currentQuestion?.questionId}'),
              state: _state,
              myId: myId,
              onAnswer: _submitAnswer,
            ),
          'reveal' => _RevealView(
              key: ValueKey('r_${_state.currentReveal?.questionId}'),
              quizTitle: _state.quizTitle,
              reveal: _state.currentReveal!,
              myScore: _state.myScore,
              myId: myId,
            ),
          'game_over' => _GameOverView(
              key: const ValueKey('over'),
              quizId: _state.quizId,
              quizTitle: _state.quizTitle,
              className: _state.className,
              questionCount: _state.questionCount > 0
                  ? _state.questionCount
                  : (_state.currentQuestion?.total ?? 0),
              standings: _state.standings,
              myId: myId,
              onDone: _exitToChallenges,
            ),
          'cancelled' => _CancelledView(
              key: const ValueKey('cancelled'),
              onDone: _exitToChallenges,
            ),
          _ => const Center(child: CircularProgressIndicator()),
        },
      ),
    );
  }
}

// ── Lobby View ────────────────────────────────────────────────────────────────

class _LobbyView extends StatelessWidget {
  final String quizTitle;
  final String className;
  final int questionCount;
  final List<ParticipantStanding> standings;
  final String myId;
  final VoidCallback onLeave;

  const _LobbyView({
    super.key,
    required this.quizTitle,
    required this.className,
    required this.questionCount,
    required this.standings,
    required this.myId,
    required this.onLeave,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final subtitle = [
      if (className.isNotEmpty) className,
      if (questionCount > 0) '$questionCount questions',
    ].join(' · ');

    return Column(children: [
      Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(18, topPad + 14, 18, 22),
        decoration: BoxDecoration(
          gradient: AppTheme.headerGradient,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(30),
            bottomRight: Radius.circular(30),
          ),
          boxShadow: AppTheme.elevatedShadow,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(34),
                borderRadius: BorderRadius.circular(50),
                border: Border.all(color: Colors.white.withAlpha(55)),
              ),
              child: const Text(
                'LIVE LOBBY',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: onLeave,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(34),
                  borderRadius: BorderRadius.circular(50),
                  border: Border.all(color: Colors.white.withAlpha(55)),
                ),
                child: const Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.logout_rounded, color: Colors.white, size: 15),
                  SizedBox(width: 5),
                  Text(
                    'Leave',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ]),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          Text(
            quizTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 23,
              fontWeight: FontWeight.bold,
              letterSpacing: -0.3,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ],
        ]),
      ),
      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(children: [
            // ── Ready Card (Image 1) ──────────────────────────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: AppTheme.softShadow,
              ),
              child: Column(children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: const BoxDecoration(
                    color: Color(0xFFF3F7FD),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1D6FE9),
                      shape: BoxShape.circle,
                      boxShadow: AppTheme.glowShadow,
                    ),
                    child: const Icon(Icons.bolt_rounded,
                        size: 34, color: Colors.white),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  "You're in! Get ready...",
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your teacher will start soon. Answer fast — speed earns bonus points.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppTheme.mutedForeground,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 16),

            // ── Players Joined Chips Card ─────────────────────────────────
            Container(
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
                  Text(
                    '${standings.length} player${standings.length == 1 ? '' : 's'} joined',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppTheme.mutedForeground,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (standings.isEmpty)
                    const Text('Joining lobby…',
                        style: TextStyle(color: AppTheme.mutedForeground))
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: standings.map((p) {
                        final isMe = p.studentId == myId;
                        final firstName = p.displayName.split(' ').first;
                        return Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: isMe
                                ? const Color(0xFF1D6FE9)
                                : const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(50),
                          ),
                          child: Text(
                            isMe ? '$firstName (You)' : firstName,
                            style: TextStyle(
                              color: isMe ? Colors.white : AppTheme.primaryDark,
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                ],
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

// ── Question View ─────────────────────────────────────────────────────────────

class _QuestionView extends StatelessWidget {
  final _DuelState state;
  final String myId;
  final void Function(String) onAnswer;

  const _QuestionView({
    super.key,
    required this.state,
    required this.myId,
    required this.onAnswer,
  });

  @override
  Widget build(BuildContext context) {
    final q = state.currentQuestion!;
    final topPad = MediaQuery.of(context).padding.top;
    final progress = q.total > 0 ? (q.index + 1) / q.total : 0.0;
    final isUrgent = state.timerSeconds <= 5;
    final myRankIdx = state.standings.indexWhere((p) => p.studentId == myId);
    final rankLabel = myRankIdx >= 0
        ? '#${myRankIdx + 1} / ${state.standings.length}'
        : '#—';

    return Column(children: [
      Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(20, topPad + 14, 20, 18),
        decoration: BoxDecoration(
          gradient: AppTheme.headerGradient,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(28),
            bottomRight: Radius.circular(28),
          ),
          boxShadow: AppTheme.elevatedShadow,
        ),
        child: Column(children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(32),
                borderRadius: BorderRadius.circular(50),
              ),
              child: Text(
                'Q ${q.index + 1} / ${q.total}',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFFACC15).withAlpha(45),
                borderRadius: BorderRadius.circular(50),
                border: Border.all(color: const Color(0xFFFDE047).withAlpha(110)),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.emoji_events_rounded,
                    size: 13, color: Color(0xFFFEF08A)),
                const SizedBox(width: 4),
                Text(
                  rankLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ]),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(32),
                borderRadius: BorderRadius.circular(50),
              ),
              child: Text(
                '${state.myScore} pts',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
            const SizedBox(width: 6),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: isUrgent ? AppTheme.destructive : Colors.white,
                borderRadius: BorderRadius.circular(50),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  Icons.timer_outlined,
                  size: 14,
                  color: isUrgent ? Colors.white : AppTheme.primaryDark,
                ),
                const SizedBox(width: 4),
                Text(
                  '${state.timerSeconds}s',
                  style: TextStyle(
                    color: isUrgent ? Colors.white : AppTheme.primaryDark,
                    fontWeight: FontWeight.w800,
                    fontSize: 12.5,
                  ),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              backgroundColor: Colors.white.withAlpha(45),
              color: Colors.white,
            ),
          ),
        ]),
      ),

      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: AppTheme.softShadow,
                ),
                child: Text(
                  q.prompt,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primaryDark,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 18),

              if (q.questionType == 'multiple_choice' && q.options != null)
                ...List.generate(q.options!.length, (idx) {
                  final opt = q.options![idx];
                  final letter = String.fromCharCode(65 + idx);
                  return _OptionButton(
                    label: opt,
                    prefix: letter,
                    selected: state.selectedAnswer == opt,
                    onTap: state.answered ? null : () => onAnswer(opt),
                  );
                })
              else if (q.questionType == 'true_false')
                Row(children: [
                  Expanded(
                    child: _OptionButton(
                      label: 'True',
                      prefix: 'T',
                      selected: state.selectedAnswer == 'True',
                      onTap: state.answered ? null : () => onAnswer('True'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _OptionButton(
                      label: 'False',
                      prefix: 'F',
                      selected: state.selectedAnswer == 'False',
                      onTap: state.answered ? null : () => onAnswer('False'),
                    ),
                  ),
                ])
              else
                _FillBlankInput(onSubmit: state.answered ? null : onAnswer),

              if (state.answered) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppTheme.secondary,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        state.totalPlayers > 0
                            ? 'Answer submitted! Waiting for others (${state.answeredCount}/${state.totalPlayers})…'
                            : 'Answer submitted! Waiting for others…',
                        style: const TextStyle(
                          color: AppTheme.primaryDark,
                          fontWeight: FontWeight.w600,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ]),
                ),
              ],
            ],
          ),
        ),
      ),
    ]);
  }
}

// ── Reveal View (Solution + Updated Leaderboard) ──────────────────────────────

class _RevealView extends StatelessWidget {
  final String quizTitle;
  final QuestionRevealEvent reveal;
  final int myScore;
  final String myId;

  const _RevealView({
    super.key,
    required this.quizTitle,
    required this.reveal,
    required this.myScore,
    required this.myId,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final myRes = reveal.results[myId];
    final isCorrect = myRes?.isCorrect ?? false;
    final pointsEarned = myRes?.pointsEarned ?? 0;
    final didAnswer = myRes != null && myRes.studentAnswer.isNotEmpty;
    final myRankIdx = reveal.participants.indexWhere((p) => p.studentId == myId);
    final rankLabel = myRankIdx >= 0
        ? 'Rank #${myRankIdx + 1} / ${reveal.participants.length}'
        : '';

    return Column(children: [
      // ── Modern Segmented Header (Mockup Image 2) ────────────────────────
      Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(18, topPad + 14, 18, 20),
        decoration: BoxDecoration(
          gradient: AppTheme.headerGradient,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(30),
            bottomRight: Radius.circular(30),
          ),
          boxShadow: AppTheme.elevatedShadow,
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Question ${reveal.index + 1} / ${reveal.total}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.3,
                      ),
                    ),
                    Text(
                      '$quizTitle · Solution',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                  ]),
            ),
            if (rankLabel.isNotEmpty) ...[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFFFACC15).withAlpha(45),
                  borderRadius: BorderRadius.circular(50),
                  border:
                      Border.all(color: const Color(0xFFFDE047).withAlpha(110)),
                ),
                child: Text(
                  rankLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(32),
                borderRadius: BorderRadius.circular(50),
              ),
              child: Text(
                '$myScore pts',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                ),
              ),
            ),
          ]),
          if (reveal.total > 0) ...[
            const SizedBox(height: 14),
            Row(
              children: List.generate(reveal.total, (i) {
                final filled = i <= reveal.index;
                return Expanded(
                  child: Container(
                    height: 5,
                    margin: EdgeInsets.only(right: i < reveal.total - 1 ? 5 : 0),
                    decoration: BoxDecoration(
                      color: filled ? Colors.white : Colors.white.withAlpha(45),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                );
              }),
            ),
          ],
        ]),
      ),

      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          child: Column(children: [
            // ── Solution Banner ───────────────────────────────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color:
                    isCorrect ? AppTheme.successSoft : AppTheme.destructiveSoft,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: isCorrect ? AppTheme.scoreHigh : AppTheme.destructive,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isCorrect ? Icons.check_rounded : Icons.close_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isCorrect
                            ? 'Correct! +$pointsEarned pts'
                            : (didAnswer ? 'Wrong answer' : "Time's up!"),
                        style: TextStyle(
                          color: isCorrect
                              ? const Color(0xFF14532D)
                              : AppTheme.destructive,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Correct answer: "${reveal.correctAnswer}"',
                        style: const TextStyle(
                          color: AppTheme.primaryDark,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 16),

            // ── Standings directly below solution (Image 2) ───────────────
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
                    const Icon(Icons.bar_chart_rounded,
                        size: 20, color: Color(0xFF1D6FE9)),
                    const SizedBox(width: 8),
                    Text(
                      'Standings after question ${reveal.index + 1}',
                      style: const TextStyle(
                        color: AppTheme.primaryDark,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 14),
                  ...List.generate(reveal.participants.length, (i) {
                    final p = reveal.participants[i];
                    final isMe = p.studentId == myId;
                    final isFirst = i == 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      decoration: BoxDecoration(
                        color: isMe
                            ? const Color(0xFF1D6FE9)
                            : const Color(0xFFF3F6FA),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: isMe
                                ? Colors.white.withAlpha(50)
                                : (isFirst
                                    ? const Color(0xFFFACC15)
                                    : const Color(0xFFDCEAFE)),
                            shape: BoxShape.circle,
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '${i + 1}',
                            style: TextStyle(
                              color: isMe ? Colors.white : AppTheme.primaryDark,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        CircleAvatar(
                          radius: 16,
                          backgroundColor: isMe
                              ? Colors.white.withAlpha(45)
                              : const Color(0xFFDCEAFE),
                          child: Text(
                            p.initials,
                            style: TextStyle(
                              color: isMe
                                  ? Colors.white
                                  : const Color(0xFF1D6FE9),
                              fontWeight: FontWeight.bold,
                              fontSize: 11,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            isMe ? '${p.displayName} (You)' : p.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isMe ? Colors.white : AppTheme.primaryDark,
                              fontWeight:
                                  isMe ? FontWeight.bold : FontWeight.w600,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        Text(
                          '${p.score} pts',
                          style: TextStyle(
                            color: isMe ? Colors.white : const Color(0xFF1D6FE9),
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                          ),
                        ),
                      ]),
                    );
                  }),
                  const SizedBox(height: 4),
                  const Center(
                    child: Text(
                      'Waiting for teacher to start next question…',
                      style: TextStyle(
                        color: AppTheme.mutedForeground,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _OptionButton extends StatelessWidget {
  final String label;
  final String prefix;
  final bool selected;
  final VoidCallback? onTap;

  const _OptionButton({
    required this.label,
    required this.prefix,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = selected ? AppTheme.surfaceAltAccent : Colors.white;
    final borderColor = selected ? AppTheme.primary : AppTheme.border;
    final badgeBg = selected ? AppTheme.primary : AppTheme.secondary;
    final badgeText = selected ? Colors.white : AppTheme.primaryDark;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: borderColor,
                width: selected ? 1.8 : 1,
              ),
              boxShadow: AppTheme.softShadow,
            ),
            child: Row(children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: badgeBg,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Text(
                  prefix,
                  style: TextStyle(
                    color: badgeText,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    color: AppTheme.primaryDark,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _FillBlankInput extends StatefulWidget {
  final void Function(String)? onSubmit;
  const _FillBlankInput({this.onSubmit});

  @override
  State<_FillBlankInput> createState() => _FillBlankInputState();
}

class _FillBlankInputState extends State<_FillBlankInput> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _ctrl.text.trim();
    if (text.isEmpty || widget.onSubmit == null) return;
    widget.onSubmit!(text);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppTheme.softShadow,
      ),
      child: Row(children: [
        Expanded(
          child: TextField(
            controller: _ctrl,
            enabled: widget.onSubmit != null,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              filled: true,
              fillColor: AppTheme.surfaceAlt,
              hintText: 'Type your answer…',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppTheme.border),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          height: 48,
          child: FilledButton(
            onPressed: widget.onSubmit != null ? _submit : null,
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Send',
                style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      ]),
    );
  }
}

// ── Game Over / Podium View ───────────────────────────────────────────────────

class _GameOverView extends StatelessWidget {
  final String quizId;
  final String quizTitle;
  final String className;
  final int questionCount;
  final List<ParticipantStanding> standings;
  final String myId;
  final VoidCallback onDone;

  const _GameOverView({
    super.key,
    required this.quizId,
    required this.quizTitle,
    required this.className,
    required this.questionCount,
    required this.standings,
    required this.myId,
    required this.onDone,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final myRank = standings.indexWhere((p) => p.studentId == myId);
    final myStanding = myRank >= 0 ? standings[myRank] : null;
    final won = myRank == 0;

    final rankTitle = myRank < 0
        ? 'Challenge Complete!'
        : (won ? "You're #1!" : 'You finished #${myRank + 1}!');
    final subtitle = won && className.isNotEmpty
        ? 'Champion of $className 🎉'
        : (className.isNotEmpty ? className : 'Final Results');

    return Column(children: [
      // ── Trophy Header with Back Arrow ───────────────────────────────────
      Container(
        width: double.infinity,
        padding: EdgeInsets.fromLTRB(18, topPad + 12, 18, 22),
        decoration: BoxDecoration(
          gradient: AppTheme.headerGradient,
          borderRadius: const BorderRadius.only(
            bottomLeft: Radius.circular(30),
            bottomRight: Radius.circular(30),
          ),
          boxShadow: AppTheme.elevatedShadow,
        ),
        child: Column(children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: onDone,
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
              const Spacer(),
              Container(
                width: 56,
                height: 56,
                decoration: const BoxDecoration(
                  color: Color(0xFFFACC15),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.emoji_events_outlined,
                    color: AppTheme.primaryDark, size: 30),
              ),
              const Spacer(),
              const SizedBox(width: 38),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            quizTitle.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white70,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            rankTitle,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: _HeaderMetricBox(
                icon: Icons.local_fire_department_outlined,
                value: '${myStanding?.score ?? 0}',
                label: 'POINTS',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeaderMetricBox(
                icon: Icons.track_changes_rounded,
                value: questionCount > 0
                    ? '${myStanding?.correctCount ?? 0}/$questionCount'
                    : '${myStanding?.correctCount ?? 0}',
                label: 'CORRECT',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeaderMetricBox(
                icon: Icons.leaderboard_outlined,
                value: myRank >= 0 ? '#${myRank + 1}' : '—',
                label: 'RANK',
              ),
            ),
          ]),
        ]),
      ),

      Expanded(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
          child: Column(children: [
            if (standings.isNotEmpty) ...[
              _PodiumCard(standings: standings, myId: myId),
              const SizedBox(height: 16),
            ],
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
                    'Final standings',
                    style: TextStyle(
                      color: AppTheme.primaryDark,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  ...List.generate(standings.length, (i) {
                    final p = standings[i];
                    return _LeaderboardPillRow(
                      rank: i + 1,
                      standing: p,
                      isMe: p.studentId == myId,
                    );
                  }),
                ],
              ),
            ),
            if (quizId.isNotEmpty) ...[
              const SizedBox(height: 14),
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
                        builder: (_) => QuizDetailScreen(quizId: quizId, isTeacher: false),
                      ),
                    ),
                    child: Padding(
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
                                quizTitle,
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
            if (myStanding != null && myStanding.score > 0) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(
                  color: AppTheme.successSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      won
                          ? '🔥 Great job! You topped the class with ${myStanding.score} pts.'
                          : '🔥 Nice work! You scored ${myStanding.score} pts.',
                      style: const TextStyle(
                        color: Color(0xFF14532D),
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Keep practicing to climb even higher on the next challenge.',
                      style: TextStyle(
                        color: Color(0xFF166534),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ]),
        ),
      ),
    ]);
  }
}

class _HeaderMetricBox extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _HeaderMetricBox({
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(34),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withAlpha(55)),
      ),
      child: Column(children: [
        Icon(icon, color: Colors.white70, size: 15),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 9.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
      ]),
    );
  }
}

class _PodiumCard extends StatelessWidget {
  final List<ParticipantStanding> standings;
  final String myId;

  const _PodiumCard({required this.standings, required this.myId});

  @override
  Widget build(BuildContext context) {
    final first = standings.isNotEmpty ? standings[0] : null;
    final second = standings.length > 1 ? standings[1] : null;
    final third = standings.length > 2 ? standings[2] : null;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 22, 16, 0),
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
            _PodiumBar(
              rank: 2,
              standing: second,
              height: 76,
              barColor: const Color(0xFFCBD5E1),
              avatarBg: const Color(0xFFCBD5E1),
              isMe: second.studentId == myId,
            ),
            const SizedBox(width: 12),
          ],
          if (first != null)
            _PodiumBar(
              rank: 1,
              standing: first,
              height: 108,
              barColor: const Color(0xFFFACC15),
              avatarBg: const Color(0xFFFACC15),
              isMe: first.studentId == myId,
              showCrown: true,
            ),
          if (third != null) ...[
            const SizedBox(width: 12),
            _PodiumBar(
              rank: 3,
              standing: third,
              height: 58,
              barColor: const Color(0xFFE9C48A),
              avatarBg: const Color(0xFFE9C48A),
              isMe: third.studentId == myId,
            ),
          ],
        ],
      ),
    );
  }
}

class _PodiumBar extends StatelessWidget {
  final int rank;
  final ParticipantStanding standing;
  final double height;
  final Color barColor;
  final Color avatarBg;
  final bool isMe;
  final bool showCrown;

  const _PodiumBar({
    required this.rank,
    required this.standing,
    required this.height,
    required this.barColor,
    required this.avatarBg,
    required this.isMe,
    this.showCrown = false,
  });

  @override
  Widget build(BuildContext context) {
    final ringColor =
        (rank == 1 || isMe) ? const Color(0xFF1D6FE9) : Colors.white;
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
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13.5,
              color: isMe ? const Color(0xFF1D6FE9) : AppTheme.primaryDark,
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

class _LeaderboardPillRow extends StatelessWidget {
  final int rank;
  final ParticipantStanding standing;
  final bool isMe;

  const _LeaderboardPillRow({
    required this.rank,
    required this.standing,
    required this.isMe,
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: isMe ? AppTheme.primary : const Color(0xFFF3F6FA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: isMe ? Colors.white.withAlpha(50) : badgeBg,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            '$rank',
            style: TextStyle(
              color: isMe ? Colors.white : AppTheme.primaryDark,
              fontSize: 12.5,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            isMe ? '${standing.displayName} (You)' : standing.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: isMe ? Colors.white : AppTheme.primaryDark,
              fontSize: 14,
              fontWeight: isMe ? FontWeight.bold : FontWeight.w600,
            ),
          ),
        ),
        Text(
          '${standing.score} pts',
          style: TextStyle(
            color: isMe ? Colors.white : AppTheme.primaryDark,
            fontWeight: FontWeight.bold,
            fontSize: 13.5,
          ),
        ),
      ]),
    );
  }
}

class _CancelledView extends StatelessWidget {
  final VoidCallback onDone;
  const _CancelledView({super.key, required this.onDone});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: AppTheme.destructiveSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.cancel_outlined,
                size: 38, color: AppTheme.destructive),
          ),
          const SizedBox(height: 16),
          const Text(
            'Challenge Cancelled',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryDark,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'The teacher has cancelled this live challenge.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.mutedForeground),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onDone,
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('Back to Challenges'),
          ),
        ]),
      ),
    );
  }
}
