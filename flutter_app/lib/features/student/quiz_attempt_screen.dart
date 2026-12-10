import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

class QuizAttemptScreen extends ConsumerStatefulWidget {
  final String quizId;
  const QuizAttemptScreen({super.key, required this.quizId});
  @override
  ConsumerState<QuizAttemptScreen> createState() => _QuizAttemptScreenState();
}

class _QuizAttemptScreenState extends ConsumerState<QuizAttemptScreen>
    with SingleTickerProviderStateMixin {
  Map<String, dynamic>? _quizMeta;
  List _questions = [];
  Map<String, String> _answers = {};
  // time_spent_seconds per question_id
  final Map<String, int> _timeSpent = {};
  final Map<int, TextEditingController> _controllers = {};

  int _current = 0;
  bool _loading = true;
  bool _submitting = false;
  bool _started = false;
  String? _error;

  // Timer
  int? _timeLimitSeconds;   // from quiz meta (null = no timer)
  int _secondsLeft = 0;
  Timer? _timer;
  DateTime? _questionStartedAt;

  late AnimationController _slideCtrl;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
    _slideAnim = Tween<Offset>(begin: const Offset(1, 0), end: Offset.zero)
        .animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOut));
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slideCtrl.dispose();
    for (final c in _controllers.values) c.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final resp = await ref.read(dioProvider).get('/quizzes/${widget.quizId}/');
      setState(() {
        _quizMeta = Map<String, dynamic>.from(resp.data as Map);
        _questions = (_quizMeta?['questions'] as List?) ?? [];
        _timeLimitSeconds = _quizMeta?['time_limit_seconds'] as int?;
        _loading = false;
      });
    } catch (e) {
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  // ── Timer management ─────────────────────────────────────────────────────

  void _startTimer() {
    _timer?.cancel();
    if (_timeLimitSeconds == null) return;
    _secondsLeft = _timeLimitSeconds!;
    _questionStartedAt = DateTime.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _secondsLeft--;
        if (_secondsLeft <= 0) {
          _onTimerExpired();
        }
      });
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _recordTimeSpent() {
    if (_questionStartedAt == null) return;
    final qId = _questions[_current]['id'].toString();
    final elapsed = DateTime.now().difference(_questionStartedAt!).inSeconds;
    final limit = _timeLimitSeconds ?? elapsed;
    _timeSpent[qId] = elapsed.clamp(0, limit + 5); // +5s tolerance
    _questionStartedAt = null;
  }

  void _onTimerExpired() {
    _stopTimer();
    _recordTimeSpent();
    final qId = _questions[_current]['id'].toString();
    // Mark as empty if no answer given
    _answers.putIfAbsent(qId, () => '');
    final isLast = _current == _questions.length - 1;
    if (isLast) {
      _submit();
    } else {
      _slideCtrl.forward(from: 0);
      setState(() { _current++; _error = null; });
      _startTimer();
    }
  }

  // ── Submit ────────────────────────────────────────────────────────────────

  Future<void> _submit() async {
    _stopTimer();
    _recordTimeSpent();

    // Ensure every question has an entry (empty string for unanswered/expired)
    for (final q in _questions) {
      final qId = q['id'].toString();
      _answers.putIfAbsent(qId, () => '');
    }

    // Without timer: block if any question is genuinely unanswered
    final hasTimer = _timeLimitSeconds != null;
    if (!hasTimer) {
      final unanswered = _questions
          .where((q) => (_answers[q['id'].toString()] ?? '').isEmpty)
          .toList();
      if (unanswered.isNotEmpty) {
        setState(() => _error = 'Answer all ${_questions.length} questions before submitting.');
        return;
      }
    }

    setState(() { _submitting = true; _error = null; });
    try {
      final resp = await ref.read(dioProvider).post(
        '/quizzes/${widget.quizId}/submit/',
        data: {
          'answers': _questions.map((q) {
            final qId = q['id'].toString();
            return {
              'question_id': qId,
              'student_answer': _answers[qId] ?? '',
              if (_timeSpent.containsKey(qId))
                'time_spent_seconds': _timeSpent[qId],
            };
          }).toList(),
        },
      );
      if (mounted) {
        triggerContentRefresh(ref);
        context.pushReplacement(
          '/student/quizzes/${widget.quizId}/result?submissionId=${resp.data['submission_id']}',
        );
      }
    } on DioException catch (e) {
      setState(() {
        _error = e.response?.data?['detail'] ?? 'Submission failed.';
        _submitting = false;
      });
    }
  }

  void _goNext() {
    _stopTimer();
    _recordTimeSpent();
    _slideCtrl.forward(from: 0);
    setState(() { _current++; _error = null; });
    _startTimer();
  }

  void _goBack() {
    _stopTimer();
    _recordTimeSpent();
    setState(() { _current--; _error = null; });
    _startTimer();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingCenter());
    if (_error != null && _questions.isEmpty) {
      return Scaffold(body: ErrorBanner(message: _error!));
    }
    if (!_started) return _buildCoverScreen();
    return _buildQuestionScreen();
  }

  // ── Cover screen ──────────────────────────────────────────────────────────

  Widget _buildCoverScreen() {
    final title = _quizMeta?['title'] as String? ?? 'Quiz';
    final topic = _quizMeta?['topic'] as String? ?? '';
    final desc  = _quizMeta?['description'] as String? ?? '';
    final qCount = _questions.length;
    final hasTimer = _timeLimitSeconds != null;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              icon: const Icon(Icons.close_rounded, color: AppTheme.primaryDark),
              onPressed: () => context.pop(),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 90, height: 90,
                    decoration: BoxDecoration(
                      gradient: AppTheme.headerGradient,
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: AppTheme.glowShadow,
                    ),
                    child: const Icon(Icons.quiz_rounded, color: Colors.white, size: 46),
                  ),
                  const SizedBox(height: 28),
                  Text(title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: AppTheme.primaryDark, fontSize: 26,
                          fontWeight: FontWeight.bold, height: 1.2)),
                  if (topic.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(topic,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: AppTheme.mutedForeground, fontSize: 14,
                            fontWeight: FontWeight.w600)),
                  ],
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(desc,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: AppTheme.mutedForeground, fontSize: 13, height: 1.5)),
                  ],
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 10,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      _CoverPill(icon: Icons.quiz_outlined, label: '$qCount questions'),
                      if (hasTimer)
                        _CoverPill(
                          icon: Icons.timer_outlined,
                          label: '${_timeLimitSeconds}s / question',
                          highlight: true,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 0, 32, 32),
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: AppTheme.headerGradient,
                borderRadius: BorderRadius.circular(50),
                boxShadow: AppTheme.glowShadow,
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(50),
                child: InkWell(
                  borderRadius: BorderRadius.circular(50),
                  onTap: () {
                    _slideCtrl.forward(from: 0);
                    setState(() => _started = true);
                    _startTimer();
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text('Start Quiz',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: Colors.white)),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  // ── Question screen ───────────────────────────────────────────────────────

  Widget _buildQuestionScreen() {
    final q = _questions[_current];
    final qId = q['id'].toString();
    final options = q['options'] as List?;
    final isLast = _current == _questions.length - 1;
    final progress = (_current + 1) / _questions.length;
    final answeredCount = _answers.length;
    final hasTimer = _timeLimitSeconds != null;
    final timerPct = hasTimer ? (_secondsLeft / _timeLimitSeconds!).clamp(0.0, 1.0) : 1.0;
    final timerColor = hasTimer
        ? (_secondsLeft > _timeLimitSeconds! * 0.4
            ? AppTheme.accentQuiz
            : _secondsLeft > _timeLimitSeconds! * 0.2
                ? AppTheme.accentSpelling
                : AppTheme.destructive)
        : AppTheme.primary;

    _controllers.putIfAbsent(
        _current, () => TextEditingController(text: _answers[qId] ?? ''));

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Progress + timer header ───────────────────────────────────────
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(
              16, MediaQuery.of(context).padding.top + 8, 16, 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            IconButton(
              icon: const Icon(Icons.close_rounded, color: AppTheme.primaryDark, size: 22),
              onPressed: () => context.pop(),
            ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Text('${_current + 1} / ${_questions.length}',
                      style: const TextStyle(color: AppTheme.primaryDark,
                          fontWeight: FontWeight.bold, fontSize: 13)),
                  Text('$answeredCount answered',
                      style: const TextStyle(color: AppTheme.mutedForeground, fontSize: 12)),
                ]),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    backgroundColor: AppTheme.secondary,
                    color: AppTheme.primary,
                    minHeight: 5,
                  ),
                ),
              ]),
            ),
            // Timer bubble
            if (hasTimer) ...[
              const SizedBox(width: 12),
              _TimerBubble(
                secondsLeft: _secondsLeft,
                pct: timerPct,
                color: timerColor,
              ),
            ],
          ]),
        ),

        // ── Question card ─────────────────────────────────────────────────
        Expanded(
          child: SlideTransition(
            position: _slideAnim,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.border),
                    boxShadow: AppTheme.softShadow,
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Question ${_current + 1}',
                        style: const TextStyle(color: AppTheme.primary, fontSize: 12,
                            fontWeight: FontWeight.w600, letterSpacing: 0.5)),
                    const SizedBox(height: 10),
                    Text(q['prompt'] as String? ?? '',
                        style: const TextStyle(
                            color: AppTheme.primaryDark, fontSize: 18,
                            fontWeight: FontWeight.w600, height: 1.4)),
                  ]),
                ),

                const SizedBox(height: 20),

                if (_error != null) ...[
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.red.withAlpha(30),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.red.withAlpha(60)),
                    ),
                    child: Text(_error!,
                        style: const TextStyle(color: Colors.redAccent, fontSize: 13)),
                  ),
                  const SizedBox(height: 12),
                ],

                if (options != null && options.isNotEmpty)
                  ...options.asMap().entries.map((e) {
                    final opt = e.value.toString();
                    final letter = String.fromCharCode(65 + e.key);
                    final selected = _answers[qId] == opt;
                    return GestureDetector(
                      onTap: () {
                        setState(() => _answers[qId] = opt);
                        // With timer: auto-advance immediately after selection
                        if (hasTimer) {
                          Future.delayed(const Duration(milliseconds: 300), () {
                            if (!mounted) return;
                            final stillLast = _current == _questions.length - 1;
                            if (stillLast) {
                              _submit();
                            } else {
                              _goNext();
                            }
                          });
                        }
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: selected ? AppTheme.primary : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? AppTheme.primary : AppTheme.border,
                            width: selected ? 1.5 : 1,
                          ),
                          boxShadow: selected ? AppTheme.glowShadow : AppTheme.softShadow,
                        ),
                        child: Row(children: [
                          Container(
                            width: 32, height: 32,
                            decoration: BoxDecoration(
                              color: selected ? Colors.white.withAlpha(45) : AppTheme.secondary,
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                              child: Text(letter,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                    color: selected ? Colors.white : AppTheme.primaryDark,
                                  )),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(opt,
                                style: TextStyle(
                                  fontSize: 15,
                                  color: selected ? Colors.white : AppTheme.primaryDark,
                                  fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                                )),
                          ),
                          if (selected)
                            const Icon(Icons.check_circle_rounded,
                                color: Colors.white, size: 20),
                        ]),
                      ),
                    );
                  })
                else
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.border),
                    ),
                    child: TextField(
                      controller: _controllers[_current],
                      style: const TextStyle(color: AppTheme.primaryDark, fontSize: 15),
                      decoration: const InputDecoration(
                        hintText: 'Type your answer here...',
                        hintStyle: TextStyle(color: AppTheme.mutedForeground),
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(16),
                      ),
                      maxLines: 3,
                      onChanged: (v) => _answers[qId] = v,
                    ),
                  ),
              ]),
            ),
          ),
        ),

        // ── Navigation bar — hidden in timer mode ─────────────────────────
        if (!hasTimer)
          Container(
            padding: EdgeInsets.fromLTRB(
                20, 12, 20, MediaQuery.of(context).padding.bottom + 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: Row(children: [
              if (_current > 0)
                OutlinedButton(
                  onPressed: _goBack,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primaryDark,
                    side: const BorderSide(color: AppTheme.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
                  ),
                  child: const Text('Back'),
                )
              else
                const SizedBox(width: 80),
              const Spacer(),
              if (!isLast)
                FilledButton(
                  onPressed: _goNext,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primaryDark,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 13),
                  ),
                  child: const Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('Next', style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(width: 6),
                    Icon(Icons.arrow_forward_rounded, size: 18),
                  ]),
                )
              else
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.accentQuiz,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                  ),
                  child: _submitting
                      ? const SizedBox(width: 20, height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.send_rounded, size: 18),
                          SizedBox(width: 6),
                          Text('Submit', style: TextStyle(fontWeight: FontWeight.bold)),
                        ]),
                ),
            ]),
          )
        else
          // Timer mode: just bottom safe area padding
          SizedBox(height: MediaQuery.of(context).padding.bottom + 12),
      ]),
    );
  }
}

// ── Timer bubble ──────────────────────────────────────────────────────────────

class _TimerBubble extends StatelessWidget {
  final int secondsLeft;
  final double pct;
  final Color color;
  const _TimerBubble({required this.secondsLeft, required this.pct, required this.color});

  @override
  Widget build(BuildContext context) {
    return Stack(alignment: Alignment.center, children: [
      SizedBox(
        width: 48, height: 48,
        child: CircularProgressIndicator(
          value: pct,
          strokeWidth: 3,
          backgroundColor: AppTheme.secondary,
          color: color,
          strokeCap: StrokeCap.round,
        ),
      ),
      Text(
        '$secondsLeft',
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.bold,
          fontSize: 14,
        ),
      ),
    ]);
  }
}

// ── Cover screen pill ─────────────────────────────────────────────────────────

class _CoverPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlight;
  const _CoverPill({required this.icon, required this.label, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    if (label.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: highlight ? AppTheme.warningBg : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: highlight ? AppTheme.accentSpelling : AppTheme.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: highlight ? AppTheme.warningForeground : AppTheme.primary, size: 15),
        const SizedBox(width: 6),
        Text(label,
            style: TextStyle(
                color: highlight ? AppTheme.warningForeground : AppTheme.primaryDark,
                fontSize: 13,
                fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
