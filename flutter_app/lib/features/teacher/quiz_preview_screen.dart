import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Quiz Preview Screen — light app theme (teacher-side, no submission saved)
// ─────────────────────────────────────────────────────────────────────────────

class QuizPreviewScreen extends ConsumerStatefulWidget {
  final String quizId;
  const QuizPreviewScreen({super.key, required this.quizId});
  @override
  ConsumerState<QuizPreviewScreen> createState() => _QuizPreviewScreenState();
}

class _QuizPreviewScreenState extends ConsumerState<QuizPreviewScreen>
    with TickerProviderStateMixin {
  Map<String, dynamic>? _quizMeta;
  List _questions = [];
  final Map<String, String> _answers = {};
  final Map<int, TextEditingController> _controllers = {};

  int _current = 0;
  bool _loading = true;
  bool _started = false;
  bool _showingResults = false;
  String? _error;

  int? _timeLimitSeconds;
  int _secondsLeft = 0;
  Timer? _timer;

  late AnimationController _slideCtrl;
  late Animation<Offset> _slideAnim;
  late AnimationController _fadeCtrl;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _slideCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 280));
    _slideAnim = Tween<Offset>(begin: const Offset(0.25, 0), end: Offset.zero)
        .animate(CurvedAnimation(parent: _slideCtrl, curve: Curves.easeOutCubic));

    _fadeCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 350));
    _fadeAnim = CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut);

    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slideCtrl.dispose();
    _fadeCtrl.dispose();
    for (final c in _controllers.values) {
      c.dispose();
    }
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
      _fadeCtrl.forward();
    } catch (e) {
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (_timeLimitSeconds == null) return;
    _secondsLeft = _timeLimitSeconds!;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _secondsLeft--;
        if (_secondsLeft <= 0) _onTimerExpired();
      });
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _onTimerExpired() {
    _stopTimer();
    final isLast = _current == _questions.length - 1;
    if (isLast) {
      _finishPreview();
      return;
    }
    _animateNext();
  }

  void _animateNext() {
    _stopTimer();
    _slideCtrl.forward(from: 0);
    setState(() {
      _current++;
      _error = null;
    });
    _startTimer();
  }

  void _finishPreview() {
    _stopTimer();
    _fadeCtrl.forward(from: 0);
    setState(() => _showingResults = true);
  }

  void _goBack() {
    _stopTimer();
    setState(() {
      _current--;
      _error = null;
    });
    _startTimer();
  }

  void _closePreview() {
    _stopTimer();
    context.pop();
  }

  void _startQuiz() {
    _slideCtrl.forward(from: 0);
    setState(() => _started = true);
    _startTimer();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: AppTheme.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null && _questions.isEmpty) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: ErrorBanner(message: _error!),
      );
    }
    if (!_started) return _buildCoverScreen();
    if (_showingResults) return _buildResultsScreen();
    return _buildQuestionScreen();
  }

  // ── Cover Screen ───────────────────────────────────────────────────────────

  Widget _buildCoverScreen() {
    final title = _quizMeta?['title'] as String? ?? 'Quiz';
    final topic = _quizMeta?['topic'] as String? ?? '';
    final qCount = _questions.length;
    final hasTimer = _timeLimitSeconds != null;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SafeArea(
          child: Column(children: [
            const _PreviewBanner(),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 0, 0),
                child: IconButton(
                  icon: const Icon(Icons.close_rounded, color: AppTheme.primaryDark),
                  onPressed: _closePreview,
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 96, height: 96,
                      decoration: BoxDecoration(
                        gradient: AppTheme.headerGradient,
                        borderRadius: BorderRadius.circular(26),
                        boxShadow: AppTheme.elevatedShadow,
                      ),
                      child: const Icon(Icons.quiz_rounded,
                          color: Colors.white, size: 48),
                    ),
                    const SizedBox(height: 26),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: AppTheme.primaryDark,
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        height: 1.2,
                        letterSpacing: -0.4,
                      ),
                    ),
                    if (topic.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(topic,
                          style: const TextStyle(
                              color: AppTheme.mutedForeground, fontSize: 15)),
                    ],
                    const SizedBox(height: 24),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        _CoverPill(
                          icon: Icons.quiz_outlined,
                          label: '$qCount question${qCount != 1 ? 's' : ''}',
                        ),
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
              padding: EdgeInsets.fromLTRB(
                  24, 0, 24, MediaQuery.of(context).padding.bottom + 24),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _startQuiz,
                  icon: const Icon(Icons.play_arrow_rounded, size: 22),
                  label: const Text('Start Preview',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // ── Question Screen ────────────────────────────────────────────────────────

  Widget _buildQuestionScreen() {
    final q = _questions[_current];
    final qId = q['id'].toString();
    final options = q['options'] as List?;
    final isLast = _current == _questions.length - 1;
    final progress = (_current + 1) / _questions.length;
    final hasTimer = _timeLimitSeconds != null;
    final timerPct =
        hasTimer ? (_secondsLeft / _timeLimitSeconds!).clamp(0.0, 1.0) : 1.0;
    final timerColor = hasTimer
        ? (_secondsLeft > _timeLimitSeconds! * 0.5
            ? AppTheme.scoreHigh
            : _secondsLeft > _timeLimitSeconds! * 0.25
                ? AppTheme.accentSpelling
                : AppTheme.destructive)
        : AppTheme.primary;

    _controllers.putIfAbsent(
        _current, () => TextEditingController(text: _answers[qId] ?? ''));

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        const _PreviewBanner(),

        // ── Header ───────────────────────────────────────────────────────
        Container(
          color: Colors.white,
          padding: EdgeInsets.fromLTRB(
              16, MediaQuery.of(context).padding.top + 8, 16, 12),
          child: Column(children: [
            Row(children: [
              IconButton(
                icon: const Icon(Icons.close_rounded, color: AppTheme.primaryDark),
                onPressed: _closePreview,
              ),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('${_current + 1}',
                        style: const TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 20,
                            fontWeight: FontWeight.bold)),
                    Text(' / ${_questions.length}',
                        style: const TextStyle(
                            color: AppTheme.mutedForeground, fontSize: 18)),
                  ],
                ),
              ),
              if (hasTimer)
                _TimerBubble(
                    secondsLeft: _secondsLeft, pct: timerPct, color: timerColor)
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppTheme.secondary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('${_answers.length} answered',
                      style: const TextStyle(
                          color: AppTheme.mutedForeground,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)),
                ),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: AppTheme.secondary,
                valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                minHeight: 6,
              ),
            ),
          ]),
        ),

        // ── Question card ────────────────────────────────────────────────
        Expanded(
          child: SlideTransition(
            position: _slideAnim,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.border),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.primary.withAlpha(22),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            'Question ${_current + 1}',
                            style: const TextStyle(
                              color: AppTheme.primary,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          q['prompt'] as String? ?? '',
                          style: const TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  if (options != null && options.isNotEmpty)
                    ...options.asMap().entries.map((e) {
                      final opt = e.value.toString();
                      final letter = String.fromCharCode(65 + e.key);
                      final selected = _answers[qId] == opt;
                      return _OptionCard(
                        letter: letter,
                        text: opt,
                        selected: selected,
                        onTap: () {
                          setState(() => _answers[qId] = opt);
                          if (hasTimer) {
                            Future.delayed(const Duration(milliseconds: 380), () {
                              if (!mounted) return;
                              final stillLast =
                                  _current == _questions.length - 1;
                              if (stillLast) {
                                _finishPreview();
                              } else {
                                _animateNext();
                              }
                            });
                          }
                        },
                      );
                    })
                  else
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.border),
                      ),
                      child: TextField(
                        controller: _controllers[_current],
                        style: const TextStyle(
                            color: AppTheme.primaryDark, fontSize: 15),
                        decoration: const InputDecoration(
                          hintText: 'Type your answer…',
                          hintStyle: TextStyle(color: AppTheme.mutedForeground),
                          border: InputBorder.none,
                          contentPadding: EdgeInsets.all(16),
                        ),
                        maxLines: 3,
                        onChanged: (v) => _answers[qId] = v,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),

        // ── Navigation bar ───────────────────────────────────────────────
        if (!hasTimer)
          Container(
            padding: EdgeInsets.fromLTRB(
                16, 12, 16, MediaQuery.of(context).padding.bottom + 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: Row(children: [
              if (_current > 0)
                OutlinedButton.icon(
                  onPressed: _goBack,
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('Back'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.primaryDark,
                    side: const BorderSide(color: AppTheme.border),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 18, vertical: 13),
                  ),
                )
              else
                const SizedBox(width: 80),
              const Spacer(),
              FilledButton.icon(
                onPressed: isLast ? _finishPreview : _animateNext,
                icon: Icon(
                  isLast ? Icons.check_rounded : Icons.arrow_forward_rounded,
                  size: 18,
                ),
                label: Text(
                  isLast ? 'Finish' : 'Next',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor:
                      isLast ? AppTheme.accentQuiz : AppTheme.primary,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ]),
          )
        else
          SizedBox(height: MediaQuery.of(context).padding.bottom + 12),
      ]),
    );
  }

  // ── Results Screen ─────────────────────────────────────────────────────────

  Widget _buildResultsScreen() {
    int correct = 0;
    for (int i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      final qId = q['id'].toString();
      final studentAns = _answers[qId] ?? '';
      final correctAns = (q['correct_answer'] as String? ?? '').trim();
      if (studentAns.trim().toLowerCase() == correctAns.toLowerCase()) {
        correct++;
      }
    }
    final total = _questions.length;
    final pct = total > 0 ? (correct / total * 100).round() : 0;
    final Color scoreColor = pct >= 80
        ? AppTheme.scoreHigh
        : pct >= 60
            ? AppTheme.accentSpelling
            : AppTheme.destructive;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SafeArea(
          child: Column(children: [
            const _PreviewBanner(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
                child: Column(children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: AppTheme.border),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: Column(children: [
                      Stack(alignment: Alignment.center, children: [
                        SizedBox(
                          width: 120, height: 120,
                          child: CircularProgressIndicator(
                            value: total > 0 ? correct / total : 0,
                            strokeWidth: 9,
                            backgroundColor: AppTheme.secondary,
                            color: scoreColor,
                            strokeCap: StrokeCap.round,
                          ),
                        ),
                        Column(mainAxisSize: MainAxisSize.min, children: [
                          Text('$pct%',
                              style: TextStyle(
                                  color: scoreColor,
                                  fontSize: 30,
                                  fontWeight: FontWeight.bold)),
                          Text('$correct / $total',
                              style: const TextStyle(
                                  color: AppTheme.mutedForeground, fontSize: 13)),
                        ]),
                      ]),
                      const SizedBox(height: 14),
                      const Text('Preview Results',
                          style: TextStyle(
                              color: AppTheme.primaryDark,
                              fontSize: 17,
                              fontWeight: FontWeight.bold)),
                    ]),
                  ),
                  const SizedBox(height: 20),

                  const Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Review',
                        style: TextStyle(
                            color: AppTheme.primaryDark,
                            fontSize: 16,
                            fontWeight: FontWeight.bold)),
                  ),
                  const SizedBox(height: 10),

                  ...List.generate(_questions.length, (i) {
                    final q = _questions[i];
                    final qId = q['id'].toString();
                    final studentAns = _answers[qId] ?? '';
                    final correctAns = (q['correct_answer'] as String? ?? '').trim();
                    final isCorrect =
                        studentAns.trim().toLowerCase() == correctAns.toLowerCase();
                    final c = isCorrect ? AppTheme.scoreHigh : AppTheme.destructive;

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: c.withAlpha(80)),
                        boxShadow: AppTheme.softShadow,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Icon(
                              isCorrect
                                  ? Icons.check_circle_rounded
                                  : Icons.cancel_rounded,
                              color: c,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Q${i + 1}: ${q['prompt'] ?? ''}',
                                style: const TextStyle(
                                  color: AppTheme.primaryDark,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ]),
                          const SizedBox(height: 8),
                          if (!isCorrect) ...[
                            Text(
                              'Your answer: ${studentAns.isEmpty ? 'No answer' : studentAns}',
                              style: const TextStyle(
                                  color: AppTheme.destructive, fontSize: 12.5),
                            ),
                            const SizedBox(height: 3),
                          ],
                          Text(
                            'Correct answer: $correctAns',
                            style: const TextStyle(
                              color: AppTheme.scoreHigh,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                ]),
              ),
            ),

            Container(
              padding: EdgeInsets.fromLTRB(
                  20, 12, 20, MediaQuery.of(context).padding.bottom + 12),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppTheme.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _closePreview,
                  child: const Text('Close Preview',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// ── Local widgets ─────────────────────────────────────────────────────────────

class _PreviewBanner extends StatelessWidget {
  const _PreviewBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 16),
      color: AppTheme.warningBg,
      child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.visibility_outlined,
            color: AppTheme.warningForeground, size: 14),
        SizedBox(width: 6),
        Text(
          'PREVIEW MODE — Results will not be saved',
          style: TextStyle(
            color: AppTheme.warningForeground,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
      ]),
    );
  }
}

class _CoverPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool highlight;
  const _CoverPill({
    required this.icon,
    required this.label,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: highlight ? AppTheme.warningBg : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: highlight ? AppTheme.accentSpelling : AppTheme.border),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon,
            color: highlight ? AppTheme.warningForeground : AppTheme.primary,
            size: 15),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: highlight ? AppTheme.warningForeground : AppTheme.primaryDark,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ]),
    );
  }
}

class _OptionCard extends StatelessWidget {
  final String letter;
  final String text;
  final bool selected;
  final VoidCallback onTap;
  const _OptionCard({
    required this.letter,
    required this.text,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary : Colors.white,
          borderRadius: BorderRadius.circular(16),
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
              child: Text(
                letter,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: selected ? Colors.white : AppTheme.primaryDark,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 15,
                color: selected ? Colors.white : AppTheme.primaryDark,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
          if (selected)
            const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
        ]),
      ),
    );
  }
}

class _TimerBubble extends StatelessWidget {
  final int secondsLeft;
  final double pct;
  final Color color;
  const _TimerBubble({
    required this.secondsLeft,
    required this.pct,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(alignment: Alignment.center, children: [
      SizedBox(
        width: 44, height: 44,
        child: CircularProgressIndicator(
          value: pct,
          strokeWidth: 3.5,
          backgroundColor: AppTheme.secondary,
          color: color,
          strokeCap: StrokeCap.round,
        ),
      ),
      Text('$secondsLeft',
          style: TextStyle(
              color: color, fontWeight: FontWeight.bold, fontSize: 14)),
    ]);
  }
}
