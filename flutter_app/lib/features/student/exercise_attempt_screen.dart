import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

class ExerciseAttemptScreen extends ConsumerStatefulWidget {
  final String exerciseId;
  const ExerciseAttemptScreen({super.key, required this.exerciseId});
  @override
  ConsumerState<ExerciseAttemptScreen> createState() => _ExerciseAttemptScreenState();
}

class _ExerciseAttemptScreenState extends ConsumerState<ExerciseAttemptScreen> {
  Map<String, dynamic>? _exercise;
  String? _selectedAnswer;
  final _textCtrl = TextEditingController();
  bool _loading = true, _submitting = false, _done = false;
  bool? _isCorrect;
  String? _correctAnswer;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _textCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final resp = await ref.read(dioProvider).get('/exercises/my-exercises/');
    final all = resp.data as List;
    final ex = all.firstWhere(
      (e) => e['id'].toString() == widget.exerciseId,
      orElse: () => null,
    );
    setState(() { _exercise = ex != null ? Map<String, dynamic>.from(ex) : null; _loading = false; });
  }

  Future<void> _submit() async {
    final answer = _selectedAnswer ?? _textCtrl.text.trim();
    if (answer.isEmpty) return;
    setState(() => _submitting = true);
    try {
      final resp = await ref.read(dioProvider).post(
        '/exercises/${widget.exerciseId}/complete/',
        data: {'student_answer': answer},
      );
      setState(() {
        _done = true;
        _isCorrect = resp.data['is_correct'];
        _correctAnswer = resp.data['correct_answer'];
        _submitting = false;
      });
    } catch (_) {
      setState(() => _submitting = false);
    }
  }

  Color get _categoryColor {
    final cat = _exercise?['error_category'] as String? ?? '';
    switch (cat) {
      case 'Grammar':     return AppTheme.accentGrammar;
      case 'Vocabulary':  return AppTheme.accentVocabulary;
      case 'Conjugation': return AppTheme.accentConjugation;
      case 'Spelling':    return AppTheme.accentSpelling;
      default:            return AppTheme.primaryDark;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingCenter());
    if (_exercise == null) return const Scaffold(body: Center(child: Text('Exercise not found.')));

    final options = _exercise!['options'] as List?;
    final category = _exercise!['error_category'] as String? ?? '';
    final color = _categoryColor;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: Text(category)),
      body: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Question card
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [BoxShadow(color: AppTheme.cardShadow, blurRadius: 12, offset: Offset(0, 3))],
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: color.withAlpha(20), borderRadius: BorderRadius.circular(20)),
                    child: Text(category, style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  const SizedBox(height: 12),
                  Text(_exercise!['prompt'] as String? ?? '',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppTheme.primaryDark, height: 1.4)),
                ]),
              ),
              const SizedBox(height: 20),
              if (!_done) ...[
                if (options != null && options.isNotEmpty)
                  ...options.asMap().entries.map((entry) {
                    final opt = entry.value.toString();
                    final selected = _selectedAnswer == opt;
                    return GestureDetector(
                      onTap: () => setState(() => _selectedAnswer = opt),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        decoration: BoxDecoration(
                          color: selected ? color : Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: selected ? color : AppTheme.emptyIcon, width: selected ? 2 : 1),
                          boxShadow: selected ? [BoxShadow(color: color.withAlpha(40), blurRadius: 8, offset: const Offset(0, 2))] : [],
                        ),
                        child: Row(children: [
                          Container(
                            width: 28, height: 28,
                            decoration: BoxDecoration(
                              color: selected ? Colors.white.withAlpha(50) : AppTheme.surfaceAltAccent,
                              shape: BoxShape.circle,
                            ),
                            child: Center(child: Text(
                              String.fromCharCode(65 + entry.key),
                              style: TextStyle(fontWeight: FontWeight.bold, color: selected ? Colors.white : color),
                            )),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(opt, style: TextStyle(
                            fontSize: 15,
                            color: selected ? Colors.white : AppTheme.primaryDark,
                            fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
                          ))),
                          if (selected) const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                        ]),
                      ),
                    );
                  })
                else
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppTheme.emptyIcon),
                    ),
                    child: TextField(
                      controller: _textCtrl,
                      decoration: const InputDecoration(
                        hintText: 'Type your answer here...',
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.all(16),
                      ),
                      maxLines: 3,
                    ),
                  ),
              ] else ...[
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _isCorrect! ? AppTheme.accentQuiz.withAlpha(15) : AppTheme.accentVocabulary.withAlpha(15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: _isCorrect! ? AppTheme.accentQuiz : AppTheme.accentVocabulary),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(
                        _isCorrect! ? Icons.check_circle_rounded : Icons.cancel_rounded,
                        color: _isCorrect! ? AppTheme.accentQuiz : AppTheme.accentVocabulary,
                        size: 28,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        _isCorrect! ? 'Correct!' : 'Incorrect',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: _isCorrect! ? AppTheme.accentQuiz : AppTheme.accentVocabulary,
                          fontSize: 18,
                        ),
                      ),
                    ]),
                    if (!_isCorrect! && _correctAnswer != null) ...[
                      const SizedBox(height: 10),
                      const Text('Correct answer:', style: TextStyle(color: Colors.grey, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(_correctAnswer!, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: AppTheme.primaryDark)),
                    ],
                  ]),
                ),
              ],
            ]),
          ),
        ),
        // Bottom bar
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          decoration: const BoxDecoration(
            color: Colors.white,
            boxShadow: [BoxShadow(color: Color(0x1A0288D1), blurRadius: 10, offset: Offset(0, -4))],
          ),
          child: SizedBox(
            width: double.infinity,
            child: !_done
                ? FilledButton(
                    onPressed: _submitting ? null : _submit,
                    style: FilledButton.styleFrom(backgroundColor: color),
                    child: _submitting
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Text('Submit Answer'),
                  )
                : FilledButton(
                    onPressed: () => context.pop(),
                    child: const Text('Next Exercise'),
                  ),
          ),
        ),
      ]),
    );
  }
}
