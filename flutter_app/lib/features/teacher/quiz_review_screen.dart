import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/article_card.dart';
import '../../core/theme/app_theme.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Quiz Review / Editor  (teacher-side) — design page-refresh
// ─────────────────────────────────────────────────────────────────────────────

class QuizReviewScreen extends ConsumerStatefulWidget {
  final String quizId;
  const QuizReviewScreen({super.key, required this.quizId});

  @override
  ConsumerState<QuizReviewScreen> createState() => _QuizReviewScreenState();
}

class _QuizReviewScreenState extends ConsumerState<QuizReviewScreen> {
  Map<String, dynamic>? _quiz;
  List<Map<String, dynamic>> _questions = [];
  bool _loading = true;
  bool _publishing = false;
  bool _uploadingCover = false;
  String? _error;
  int? _expandedIndex;
  int? _timeLimitSeconds; // null = no timer

  late final TextEditingController _titleCtrl;
  late final FocusNode _titleFocus;
  late final TextEditingController _topicCtrl;
  late final FocusNode _topicFocus;
  late final TextEditingController _descCtrl;
  late final FocusNode _descFocus;
  static const int _maxDesc  = 160;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController();
    _titleFocus = FocusNode();
    _titleFocus.addListener(() { if (!_titleFocus.hasFocus) _saveTitle(); });
    _topicCtrl = TextEditingController();
    _topicFocus = FocusNode();
    _topicFocus.addListener(() { if (!_topicFocus.hasFocus) _saveTopic(); });
    _descCtrl = TextEditingController();
    _descFocus = FocusNode();
    _descFocus.addListener(() { if (!_descFocus.hasFocus) _saveDesc(); });
    _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _titleFocus.dispose();
    _topicCtrl.dispose();
    _topicFocus.dispose();
    _descCtrl.dispose();
    _descFocus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final resp = await ref.read(dioProvider).get('/quizzes/${widget.quizId}/');
      final data = Map<String, dynamic>.from(resp.data as Map);
      final rawQ = (data['questions'] as List?) ?? [];
      setState(() {
        _quiz = data;
        _questions = rawQ.map((q) => Map<String, dynamic>.from(q as Map)).toList();
        _loading = false;
        _titleCtrl.text = data['title'] as String? ?? '';
        _topicCtrl.text = data['topic'] as String? ?? '';
        _descCtrl.text  = data['description'] as String? ?? '';
        _timeLimitSeconds = data['time_limit_seconds'] as int?;
      });
    } catch (e) {
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  Future<void> _deleteQuiz() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Quiz?'),
        content: const Text('All student submissions will also be deleted. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref.read(dioProvider).delete('/quizzes/${widget.quizId}/');
      if (mounted) { _showSnack('Quiz deleted'); context.pop(true); }
    } catch (_) { _showSnack('Delete failed', error: true); }
  }

  Future<void> _publish() async {
    if (_questions.isEmpty) {
      _showSnack('Add at least one question before publishing.', error: true);
      return;
    }
    for (int i = 0; i < _questions.length; i++) {
      final q = _questions[i];
      if ((q['prompt'] as String? ?? '').trim().isEmpty) {
        _showSnack('Question ${i + 1} is missing text.', error: true);
        setState(() => _expandedIndex = i); return;
      }
      if ((q['correct_answer'] as String? ?? '').trim().isEmpty) {
        _showSnack('Question ${i + 1} has no correct answer.', error: true);
        setState(() => _expandedIndex = i); return;
      }
      final qType = q['question_type'] as String? ?? 'multiple_choice';
      if (qType == 'multiple_choice' || qType == 'true_false') {
        final opts = (q['options'] as List?)?.map((o) => o.toString().trim()).where((o) => o.isNotEmpty).toList() ?? [];
        if (opts.length < 2) {
          _showSnack('Question ${i + 1} needs at least 2 options.', error: true);
          setState(() => _expandedIndex = i); return;
        }
        final ca = (q['correct_answer'] as String).trim().toLowerCase();
        if (!opts.any((o) => o.toLowerCase() == ca)) {
          _showSnack('Question ${i + 1}: correct answer must match an option.', error: true);
          setState(() => _expandedIndex = i); return;
        }
      }
    }

    final alreadyPublished = _quiz?['published_at'] != null;

    // Si déjà publié → save questions directement sans dialogue
    if (alreadyPublished) {
      setState(() => _publishing = true);
      try {
        await _saveQuestions();
        if (mounted) { _showSnack('Quiz updated! ✓'); context.pop(true); }
      } catch (_) { _showSnack('Save failed.', error: true); }
      finally { if (mounted) setState(() => _publishing = false); }
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Publish Quiz?'),
        content: Text(
          'Students will be notified immediately.\n\n'
          '${_questions.length} question${_questions.length != 1 ? "s" : ""} ready.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.success),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Publish'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _publishing = true);
    try {
      await ref.read(dioProvider).post('/quizzes/${widget.quizId}/publish/');
      if (mounted) { _showSnack('Quiz published! 🎉'); context.pop(true); }
    } catch (_) { _showSnack('Publish failed.', error: true); }
    finally { if (mounted) setState(() => _publishing = false); }
  }

  Future<void> _saveTitle() async {
    final v = _titleCtrl.text.trim();
    if (v.isEmpty || v == (_quiz?['title'] as String? ?? '')) return;
    try {
      await ref.read(dioProvider).patch('/quizzes/${widget.quizId}/', data: {'title': v});
      setState(() => _quiz = {...?_quiz, 'title': v});
    } catch (_) {}
  }

  Future<void> _saveTopic() async {
    final v = _topicCtrl.text.trim();
    if (v == (_quiz?['topic'] as String? ?? '')) return;
    try {
      await ref.read(dioProvider).patch('/quizzes/${widget.quizId}/', data: {'topic': v});
      setState(() => _quiz = {...?_quiz, 'topic': v});
    } catch (_) {}
  }

  Future<void> _saveDesc() async {
    final newDesc = _descCtrl.text.trim();
    if (newDesc == (_quiz?['description'] as String? ?? '')) return;
    try {
      await ref.read(dioProvider).patch('/quizzes/${widget.quizId}/', data: {'description': newDesc});
      setState(() => _quiz = {...?_quiz, 'description': newDesc});
    } catch (_) {}
  }

  Future<void> _saveTimerLimit(int? seconds) async {
    setState(() => _timeLimitSeconds = seconds);
    try {
      await ref.read(dioProvider).patch(
        '/quizzes/${widget.quizId}/',
        data: {'time_limit_seconds': seconds},
      );
      _showSnack(seconds == null
          ? 'Timer removed'
          : 'Timer set: ${seconds}s per question');
    } catch (_) {
      _showSnack('Failed to save timer', error: true);
    }
  }

  Future<void> _pickAudience(BuildContext context) async {
    List<Map<String, dynamic>> classes = [];
    try {
      final resp = await ref.read(dioProvider).get('/classes/');
      classes = (resp.data as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      if (mounted) _showSnack('Could not load classes', error: true);
      return;
    }
    if (!context.mounted) return;

    final currentIds = ((_quiz?['audience_ids'] as List?) ?? [])
        .map((e) => e.toString())
        .toSet();
    final fallbackCid = _quiz?['class_id']?.toString() ?? '';
    if (currentIds.isEmpty && fallbackCid.isNotEmpty) {
      currentIds.add(fallbackCid);
    }
    bool selAll = _quiz?['audience_all'] == true || currentIds.isEmpty;
    final selIds = Set<String>.from(currentIds);

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppTheme.border,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Target Audience',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark,
                  ),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.45,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                          tileColor: selAll ? const Color(0xFFEFF6FF) : null,
                          leading: const Icon(Icons.groups_rounded,
                              color: AppTheme.primary),
                          title: const Text('All classes',
                              style: TextStyle(fontWeight: FontWeight.w600)),
                          trailing: Checkbox(
                            value: selAll,
                            activeColor: AppTheme.primary,
                            onChanged: (v) => setS(() {
                              selAll = v ?? false;
                              if (selAll) selIds.clear();
                            }),
                          ),
                          onTap: () => setS(() {
                            selAll = !selAll;
                            if (selAll) selIds.clear();
                          }),
                        ),
                        const SizedBox(height: 4),
                        ...classes.map((c) {
                          final id = c['id'].toString();
                          final name = c['name'] as String? ?? '';
                          final count = (c['student_count'] as num?)?.toInt() ?? 0;
                          final selected = !selAll && selIds.contains(id);
                          return ListTile(
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            tileColor: selected ? const Color(0xFFEFF6FF) : null,
                            leading: const Icon(Icons.class_outlined,
                                color: AppTheme.primary),
                            title: Text(name,
                                style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: Text('$count student${count == 1 ? '' : 's'}'),
                            trailing: Checkbox(
                              value: selected,
                              activeColor: AppTheme.primary,
                              onChanged: (_) => setS(() {
                                selAll = false;
                                if (selIds.contains(id)) {
                                  selIds.remove(id);
                                } else {
                                  selIds.add(id);
                                }
                              }),
                            ),
                            onTap: () => setS(() {
                              selAll = false;
                              if (selIds.contains(id)) {
                                selIds.remove(id);
                              } else {
                                selIds.add(id);
                              }
                            }),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: (selAll || selIds.isNotEmpty)
                        ? () => Navigator.pop(ctx, true)
                        : null,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(50),
                      ),
                    ),
                    child: const Text('Done',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    final pickedIds = selAll ? <String>[] : selIds.toList();
    final pickedClasses = classes
        .where((c) => pickedIds.contains(c['id'].toString()))
        .map((c) => {'id': c['id'].toString(), 'name': c['name'] as String? ?? ''})
        .toList();
    final String? newClassId = (!selAll && pickedIds.length == 1) ? pickedIds.first : null;
    final String? newClassName = selAll
        ? null
        : (pickedClasses.length == 1
            ? pickedClasses.first['name']
            : '${pickedClasses.length} classes');

    try {
      await ref.read(dioProvider).patch(
        '/quizzes/${widget.quizId}/',
        data: {
          'audience_all': selAll,
          'class_ids': pickedIds,
        },
      );
      if (mounted) {
        setState(() {
          _quiz = {
            ...?_quiz,
            'class_id': newClassId,
            'class_name': newClassName,
            'audience_all': selAll,
            'audience_ids': pickedIds,
            'audience_classes': pickedClasses,
          };
        });
        _showSnack(selAll
            ? 'Audience set to All Classes'
            : 'Audience set to $newClassName');
      }
    } catch (_) {
      if (mounted) _showSnack('Failed to update audience', error: true);
    }
  }

  Future<void> _uploadCover(Uint8List bytes, String filename, void Function(void Function())? setSheetState) async {
    setState(() => _uploadingCover = true);
    setSheetState?.call(() {});
    try {
      final url = await uploadCoverImage(
        ref.read(dioProvider),
        endpoint: '/quizzes/${widget.quizId}/cover/',
        bytes: bytes,
        filename: filename,
      );
      if (mounted) {
        setState(() => _quiz = {...?_quiz, 'cover_image': url});
        setSheetState?.call(() {});
        _showSnack('Cover image updated');
      }
    } catch (_) {
      _showSnack('Failed to upload cover image', error: true);
    } finally {
      if (mounted) {
        setState(() => _uploadingCover = false);
        setSheetState?.call(() {});
      }
    }
  }

  Future<void> _removeCover(void Function(void Function())? setSheetState) async {
    setState(() => _uploadingCover = true);
    setSheetState?.call(() {});
    try {
      await deleteCoverImage(
        ref.read(dioProvider),
        endpoint: '/quizzes/${widget.quizId}/cover/',
      );
      if (mounted) {
        setState(() => _quiz = {...?_quiz, 'cover_image': null});
        setSheetState?.call(() {});
        _showSnack('Cover image removed');
      }
    } catch (_) {
      _showSnack('Failed to remove cover image', error: true);
    } finally {
      if (mounted) {
        setState(() => _uploadingCover = false);
        setSheetState?.call(() {});
      }
    }
  }

  void _pickCoverImage(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Quiz Cover Image',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppTheme.primaryDark,
              ),
            ),
            const SizedBox(height: 14),
            CoverPickerCard(
              imageUrl: _quiz?['cover_image'] as String?,
              fallbackGradient: CoverGradients.quiz,
              fallbackIcon: Icons.quiz_rounded,
              uploading: _uploadingCover,
              onPicked: (bytes, name) => _uploadCover(bytes, name, setSheet),
              onRemoved: () => _removeCover(setSheet),
            ),
          ]),
        ),
      ),
    );
  }

  void _pickTimerLimit(BuildContext context) {
    // Options: null (off), 15, 20, 30, 45, 60, 90, 120
    final options = <int?>[null, 15, 20, 30, 45, 60, 90, 120];
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 56),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 36, height: 4,
            decoration: BoxDecoration(
                color: AppTheme.border,
                borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          const Text('Timer per question',
              style: TextStyle(fontSize: 16,
                  fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
          const SizedBox(height: 6),
          const Text('Students must answer within this time',
              style: TextStyle(fontSize: 12, color: AppTheme.mutedForeground)),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: options.map((s) {
              final selected = s == _timeLimitSeconds;
              final label = s == null ? 'No timer' : '${s}s';
              return GestureDetector(
                onTap: () {
                  Navigator.pop(context);
                  _saveTimerLimit(s);
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0xFFEFF6FF)
                        : AppTheme.secondary,
                    border: Border.all(
                      color: selected ? AppTheme.primary : Colors.transparent,
                      width: 1.5,
                    ),
                    borderRadius: BorderRadius.circular(50),
                  ),
                  child: Text(label,
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: selected
                              ? AppTheme.primary
                              : AppTheme.primaryDark)),
                ),
              );
            }).toList(),
          ),
          ]),
        ),
      ),
    );
  }

  Future<void> _saveQuestions() async {
    try {
      final cleaned = _questions.map((q) {
        final c = Map<String, dynamic>.from(q);
        final t = c['question_type'] as String? ?? 'multiple_choice';
        if (t == 'multiple_choice' || t == 'true_false') {
          c['options'] = (c['options'] as List?)?.map((o) => o.toString().trim()).where((o) => o.isNotEmpty).toList() ?? [];
        }
        return c;
      }).toList();
      await ref.read(dioProvider).put('/quizzes/${widget.quizId}/', data: {
        'title': _quiz?['title'],
        'deadline': _quiz?['deadline'],
        'questions': cleaned,
      });
    } catch (_) {
      // Silent — caller handles error display if needed
      rethrow;
    }
  }

  void _addQuestion() {
    final qType = _quiz?['question_type'] as String? ?? 'multiple_choice';
    final defaultOptions = qType == 'true_false'
        ? <String>['True', 'False']
        : <String>['', ''];
    final newQ = <String, dynamic>{
      'id': null,
      'prompt': '',
      'correct_answer': defaultOptions.first, // première option cochée par défaut
      'options': defaultOptions,
      'question_type': qType,
    };
    setState(() {
      _questions.add(newQ);
      _expandedIndex = _questions.length - 1;
    });
  }

  void _deleteQuestion(int index) {
    setState(() {
      _questions.removeAt(index);
      if (_expandedIndex == index) _expandedIndex = null;
      else if (_expandedIndex != null && _expandedIndex! > index) _expandedIndex = _expandedIndex! - 1;
    });
    _saveQuestions().catchError((_) {});
  }

  void _showSnack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppTheme.destructive : AppTheme.success,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ));
  }

  bool get _hasInvalidQuestions => _questions.any((q) {
    if ((q['prompt'] as String? ?? '').trim().isEmpty) return true;
    if ((q['correct_answer'] as String? ?? '').trim().isEmpty) return true;
    final t = q['question_type'] as String? ?? 'multiple_choice';
    if (t == 'multiple_choice' || t == 'true_false') {
      final opts = (q['options'] as List?)?.map((o) => o.toString().trim()).where((o) => o.isNotEmpty).toList() ?? [];
      if (opts.length < 2) return true;
      if (!opts.any((o) => o.toLowerCase() == (q['correct_answer'] as String).trim().toLowerCase())) return true;
    }
    return false;
  });

  Future<void> _onBack() async {
    final isDraft = _quiz != null && _quiz!['published_at'] == null;
    if (!isDraft) {
      if (mounted) context.pop();
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Save quiz as draft?'),
        content: const Text('This quiz is not published yet. Keep it in Drafts or delete it?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('keep'),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('delete'),
            child: const Text('Delete draft', style: TextStyle(color: AppTheme.destructive)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.primary),
            onPressed: () => Navigator.of(ctx).pop('draft'),
            child: const Text('Save draft'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'draft') {
      try {
        await _saveTitle();
        await _saveTopic();
        await _saveDesc();
        await _saveQuestions();
      } catch (_) {}
      triggerContentRefresh(ref);
      if (mounted) context.pop(true);
    } else if (choice == 'delete') {
      try {
        await ref.read(dioProvider).delete('/quizzes/${widget.quizId}/');
        triggerContentRefresh(ref);
        if (mounted) context.pop(true);
      } catch (_) {
        _showSnack('Delete failed', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingCenter());
    if (_error != null) return Scaffold(body: ErrorBanner(message: _error!, onRetry: _load));

    final isPublished = false; // questions always editable
    final qType = _quiz?['question_type'] as String? ?? 'multiple_choice';
    final canAct = !_hasInvalidQuestions && _questions.isNotEmpty;
    final topPad = MediaQuery.of(context).padding.top;
    final bottomPad = MediaQuery.of(context).padding.bottom;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [

        // ── Header gradient page-refresh ──────────────────────────────────
        Container(
          padding: EdgeInsets.fromLTRB(16, topPad + 16, 16, 20),
          decoration: BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(32),
              bottomRight: Radius.circular(32),
            ),
            boxShadow: AppTheme.elevatedShadow,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Top row: back + title + actions
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              // Back button
              GestureDetector(
                onTap: _onBack,
                child: Container(
                  width: 38, height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white.withAlpha(28),
                    borderRadius: BorderRadius.circular(50),
                    border: Border.all(color: Colors.white.withAlpha(50)),
                  ),
                  child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 20),
                ),
              ),
              const SizedBox(width: 10),
              // Title — éditable inline
              Expanded(
                child: TextField(
                  controller: _titleCtrl,
                  focusNode: _titleFocus,
                  enabled: true,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.3,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Quiz title…',
                    hintStyle: TextStyle(
                        color: Colors.white.withAlpha(100),
                        fontSize: 18,
                        fontWeight: FontWeight.bold),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                          color: Colors.white.withAlpha(120), width: 1.5),
                    ),
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    isDense: true,
                  ),
                  maxLines: 1,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveTitle(),
                ),
              ),
              const SizedBox(width: 8),
              // Preview button
              if (!isPublished)
                GestureDetector(
                  onTap: canAct ? () => context.push('/teacher/quizzes/${widget.quizId}/preview') : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(canAct ? 38 : 18),
                      borderRadius: BorderRadius.circular(50),
                      border: Border.all(color: Colors.white.withAlpha(canAct ? 70 : 30)),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.visibility_outlined,
                          size: 15, color: canAct ? Colors.white : Colors.white38),
                      const SizedBox(width: 5),
                      Text('Preview',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: canAct ? Colors.white : Colors.white38)),
                    ]),
                  ),
                ),
              // More menu — always visible
              ...[
                const SizedBox(width: 6),
                PopupMenuButton<String>(
                  icon: Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(28),
                      borderRadius: BorderRadius.circular(50),
                    ),
                    child: const Icon(Icons.more_vert_rounded, color: Colors.white, size: 18),
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'delete',
                      child: Row(children: [
                        Icon(Icons.delete_outline_rounded, color: AppTheme.destructive, size: 18),
                        SizedBox(width: 10),
                        Text('Delete Quiz',
                            style: TextStyle(color: AppTheme.destructive, fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ],
                  onSelected: (v) { if (v == 'delete') _deleteQuiz(); },
                ),
              ],
            ]),

            // Chips row — sans level
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              GlassChip(
                label: '${_questions.length} question${_questions.length != 1 ? "s" : ""}',
                icon: Icons.quiz_outlined,
              ),
              // Timer chip
              GestureDetector(
                onTap: () => _pickTimerLimit(context),
                child: GlassChip(
                  label: _timeLimitSeconds == null
                      ? 'No timer'
                      : '${_timeLimitSeconds}s / Q',
                  icon: _timeLimitSeconds == null
                      ? Icons.timer_off_outlined
                      : Icons.timer_outlined,
                  strong: _timeLimitSeconds != null,
                ),
              ),
              // Audience chip
              GestureDetector(
                onTap: () => _pickAudience(context),
                child: GlassChip(
                  label: (_quiz?['audience_all'] == true ||
                          (_quiz?['class_name'] as String? ?? '').isEmpty)
                      ? 'All Classes'
                      : _quiz!['class_name'] as String,
                  icon: Icons.groups_rounded,
                  strong: true,
                ),
              ),
              // Cover chip
              GestureDetector(
                onTap: () => _pickCoverImage(context),
                child: GlassChip(
                  label: (_quiz?['cover_image'] as String? ?? '').isNotEmpty
                      ? 'Cover set'
                      : 'Add cover',
                  icon: Icons.photo_outlined,
                  strong: (_quiz?['cover_image'] as String? ?? '').isNotEmpty,
                ),
              ),
            ]),

            // Description éditable
            const SizedBox(height: 10),
            Stack(
              alignment: Alignment.bottomRight,
              children: [
                TextField(
                  controller: _descCtrl,
                  focusNode: _descFocus,
                  enabled: true,
                  maxLength: _maxDesc,
                  maxLines: null,
                  minLines: 1,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _saveDesc(),
                  style: TextStyle(
                    color: Colors.white.withAlpha(220),
                    fontSize: 13,
                    height: 1.5,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Add a description…',
                    hintStyle: TextStyle(
                        color: Colors.white.withAlpha(90), fontSize: 13),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: UnderlineInputBorder(
                      borderSide: BorderSide(
                          color: Colors.white.withAlpha(100), width: 1),
                    ),
                    filled: false,
                    contentPadding: EdgeInsets.zero,
                    isDense: true,
                    counterText: '', // masquer le counter natif
                  ),
                ),
                // Counter manuel en bas à droite
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _descCtrl,
                  builder: (_, v, __) => Text(
                    '${v.text.length}/$_maxDesc',
                    style: TextStyle(
                      color: v.text.length >= _maxDesc
                          ? Colors.orangeAccent
                          : Colors.white.withAlpha(80),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),

            // Progress bar
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _quiz?['target_count'] != null && (_quiz!['target_count'] as int) > 0
                    ? (_questions.length / (_quiz!['target_count'] as int)).clamp(0.0, 1.0)
                    : _questions.isEmpty ? 0.0 : 1.0,
                backgroundColor: Colors.white.withAlpha(30),
                color: Colors.white,
                minHeight: 4,
              ),
            ),
          ]),
        ),

        // ── Published info (badge only, no lock warning) ──────────────────

        // ── Questions list ────────────────────────────────────────────────
        Expanded(
          child: _questions.isEmpty
              ? _buildEmpty()
              : ListView.separated(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 100 + bottomPad),
                  itemCount: _questions.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _QuestionCard(
                    index: i,
                    question: _questions[i],
                    total: _questions.length,
                    isExpanded: _expandedIndex == i,
                    isPublished: isPublished,
                    qType: qType,
                    onTap: () => setState(() =>
                        _expandedIndex = _expandedIndex == i ? null : i),
                    onDelete: () => _deleteQuestion(i),
                    onChanged: (updated) => setState(() => _questions[i] = updated),
                    onSave: _saveQuestions,
                  ),
                ),
        ),

        // ── Bottom bar ────────────────────────────────────────────────────
        if (!isPublished)
          Container(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottomPad),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppTheme.border)),
            ),
            child: Row(children: [
              // Add question
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton.icon(
                    onPressed: _addQuestion,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Add Question'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      minimumSize: const Size(0, 48),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(50)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Publish
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: canAct ? AppTheme.headerGradient : null,
                      color: canAct ? null : AppTheme.muted,
                      borderRadius: BorderRadius.circular(50),
                      boxShadow: canAct ? AppTheme.glowShadow : [],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(50),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(50),
                        onTap: canAct && !_publishing ? _publish : null,
                        child: Center(
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            if (_publishing)
                              const SizedBox(
                                width: 16, height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            else
                              Icon(Icons.send_rounded,
                                  size: 16,
                                  color: canAct ? Colors.white : AppTheme.mutedForeground),
                            const SizedBox(width: 6),
                            Text(
                              _publishing
                                  ? (_quiz?['published_at'] != null ? 'Saving…' : 'Publishing…')
                                  : (_quiz?['published_at'] != null ? 'Save' : 'Publish'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: canAct ? Colors.white : AppTheme.mutedForeground,
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
      ]),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Container(
          width: 80, height: 80,
          decoration: BoxDecoration(
            color: AppTheme.secondary,
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Icon(Icons.quiz_outlined, size: 38, color: AppTheme.primary),
        ),
        const SizedBox(height: 16),
        const Text('No questions yet',
            style: TextStyle(
                fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
        const SizedBox(height: 6),
        const Text('Tap "Add Question" to get started',
            style: TextStyle(color: AppTheme.mutedForeground, fontSize: 13)),
      ]),
    );
  }
}

// ── Question card ─────────────────────────────────────────────────────────────

class _QuestionCard extends StatefulWidget {
  final int index;
  final int total;
  final Map<String, dynamic> question;
  final bool isExpanded;
  final bool isPublished;
  final String qType;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final VoidCallback onSave;

  const _QuestionCard({
    required this.index,
    required this.total,
    required this.question,
    required this.isExpanded,
    required this.isPublished,
    required this.qType,
    required this.onTap,
    required this.onDelete,
    required this.onChanged,
    required this.onSave,
  });

  @override
  State<_QuestionCard> createState() => _QuestionCardState();
}

class _QuestionCardState extends State<_QuestionCard> {
  late TextEditingController _promptCtrl;
  late List<TextEditingController> _optionCtrls;
  late TextEditingController _answerCtrl;

  @override
  void initState() {
    super.initState();
    _promptCtrl = TextEditingController(text: widget.question['prompt'] as String? ?? '');
    final opts = (widget.question['options'] as List?)?.map((o) => o.toString()).toList() ?? ['', ''];
    while (opts.length < 2) opts.add('');
    _optionCtrls = opts.map((o) => TextEditingController(text: o)).toList();
    // Si pas de réponse correcte définie, cocher la première option par défaut
    final savedAnswer = widget.question['correct_answer'] as String? ?? '';
    final defaultAnswer = savedAnswer.isNotEmpty ? savedAnswer : (opts.isNotEmpty ? opts.first : '');
    _answerCtrl = TextEditingController(text: defaultAnswer);
  }

  @override
  void dispose() {
    _promptCtrl.dispose();
    for (final c in _optionCtrls) c.dispose();
    _answerCtrl.dispose();
    super.dispose();
  }

  void _emit() {
    final updated = Map<String, dynamic>.from(widget.question);
    updated['prompt'] = _promptCtrl.text;
    updated['correct_answer'] = _answerCtrl.text;
    updated['options'] = _optionCtrls.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();
    widget.onChanged(updated);
  }

  void _addOption() {
    if (_optionCtrls.length >= 5) return;
    setState(() => _optionCtrls.add(TextEditingController()));
    _emit();
  }

  void _removeOptionAt(int i) {
    if (_optionCtrls.length <= 2) return;
    final removed = _optionCtrls[i].text.trim();
    setState(() {
      _optionCtrls[i].dispose();
      _optionCtrls.removeAt(i);
      if (_answerCtrl.text.trim().toLowerCase() == removed.toLowerCase() && removed.isNotEmpty) {
        _answerCtrl.text = '';
      }
    });
    _emit();
    widget.onSave();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = widget.question['prompt'] as String? ?? '';
    final answer = widget.question['correct_answer'] as String? ?? '';
    final answered = prompt.isNotEmpty && answer.isNotEmpty;

    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // ── Collapsed header ──────────────────────────────────────────────
        InkWell(
          onTap: widget.onTap,
          borderRadius: widget.isExpanded
              ? const BorderRadius.vertical(top: Radius.circular(24))
              : BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(children: [
              // Number badge
              Container(
                width: 32, height: 32,
                decoration: BoxDecoration(
                  color: answered ? AppTheme.successSoft : AppTheme.secondary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Center(
                  child: Text('${widget.index + 1}',
                      style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: answered ? AppTheme.success : AppTheme.primaryDark)),
                ),
              ),
              const SizedBox(width: 10),
              // Question text
              Expanded(
                child: Text(
                  prompt.isEmpty ? 'Tap to edit question…' : prompt,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: prompt.isEmpty ? AppTheme.mutedForeground : AppTheme.primaryDark,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              if (!widget.isPublished)
                Icon(
                  widget.isExpanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: AppTheme.mutedForeground,
                  size: 22,
                )
              else
                const Icon(Icons.lock_outline_rounded,
                    color: AppTheme.mutedForeground, size: 18),
            ]),
          ),
        ),

        // ── Expanded editor ───────────────────────────────────────────────
        if (widget.isExpanded && !widget.isPublished) ...[
          const Divider(height: 1, color: AppTheme.border),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

              // Question prompt
              _EditorLabel('Question'),
              const SizedBox(height: 6),
              _EditorField(
                controller: _promptCtrl,
                hint: 'Write your question here…',
                maxLines: 3,
                onChanged: (_) => _emit(),
              ),
              const SizedBox(height: 16),

              // Options
              if (widget.qType == 'multiple_choice' || widget.qType == 'true_false') ...[
                Row(children: [
                  const _EditorLabel('Answers'),
                  const Spacer(),
                  Text('${_optionCtrls.length}/5',
                      style: const TextStyle(fontSize: 11, color: AppTheme.mutedForeground)),
                ]),
                const SizedBox(height: 10),
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppTheme.border),
                  ),
                  child: Column(
                    children: _optionCtrls.asMap().entries.map((e) {
                      final idx = e.key;
                      final ctrl = e.value;
                      final isCorrect = _answerCtrl.text.trim().toLowerCase() ==
                          ctrl.text.trim().toLowerCase() && ctrl.text.isNotEmpty;
                      final canDel = _optionCtrls.length > 2;
                      final isLast = idx == _optionCtrls.length - 1;

                      return Column(
                        children: [
                          InkWell(
                            onTap: () {
                              if (ctrl.text.isNotEmpty) {
                                setState(() => _answerCtrl.text = ctrl.text);
                                _emit();
                              }
                            },
                            borderRadius: BorderRadius.vertical(
                              top: idx == 0 ? const Radius.circular(16) : Radius.zero,
                              bottom: isLast ? const Radius.circular(16) : Radius.zero,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                              child: Row(children: [
                                // Radio circle
                                AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  width: 26, height: 26,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isCorrect ? AppTheme.success : Colors.transparent,
                                    border: Border.all(
                                      color: isCorrect ? AppTheme.success : AppTheme.border,
                                      width: 2,
                                    ),
                                  ),
                                  child: isCorrect
                                      ? const Icon(Icons.check_rounded, color: Colors.white, size: 15)
                                      : null,
                                ),
                                const SizedBox(width: 14),
                                // Text input
                                Expanded(
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: isCorrect
                                          ? AppTheme.successSoft
                                          : AppTheme.secondary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 2),
                                    child: TextField(
                                      controller: ctrl,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: isCorrect
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: isCorrect
                                            ? AppTheme.success
                                            : AppTheme.primaryDark,
                                      ),
                                      decoration: InputDecoration(
                                        hintText:
                                            'Option ${String.fromCharCode(65 + idx)}…',
                                        hintStyle: const TextStyle(
                                            color: AppTheme.mutedForeground,
                                            fontWeight: FontWeight.normal,
                                            fontSize: 14),
                                        isDense: true,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                vertical: 10),
                                      ),
                                      onChanged: (_) => _emit(),
                                    ),
                                  ),
                                ),
                                // Delete
                                if (canDel)
                                  GestureDetector(
                                    onTap: () => _removeOptionAt(idx),
                                    child: const Padding(
                                      padding: EdgeInsets.only(left: 8),
                                      child: Icon(Icons.close_rounded,
                                          color: AppTheme.mutedForeground, size: 16),
                                    ),
                                  ),
                              ]),
                            ),
                          ),
                          if (!isLast)
                            const Divider(height: 1, indent: 48, color: AppTheme.border),
                        ],
                      );
                    }).toList(),
                  ),
                ),

                // Add option
                if (_optionCtrls.length < 5) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _addOption,
                    child: Row(children: [
                      Container(
                        width: 22, height: 22,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: AppTheme.primary.withAlpha(100), width: 2),
                        ),
                        child: Icon(Icons.add_rounded,
                            color: AppTheme.primary.withAlpha(160), size: 14),
                      ),
                      const SizedBox(width: 12),
                      Text('Add option',
                          style: TextStyle(
                              fontSize: 13,
                              color: AppTheme.primary.withAlpha(160),
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ],
                const SizedBox(height: 6),
                Row(children: [
                  Icon(Icons.info_outline_rounded, size: 12, color: AppTheme.mutedForeground.withAlpha(140)),
                  const SizedBox(width: 4),
                  Text('Tap a row to mark it as correct',
                      style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.mutedForeground.withAlpha(140),
                          fontStyle: FontStyle.italic)),
                ]),
              ] else ...[
                // Fill-in-the-blank
                const _EditorLabel('Correct Answer'),
                const SizedBox(height: 6),
                _EditorField(
                  controller: _answerCtrl,
                  hint: 'Type the expected answer…',
                  onChanged: (_) => _emit(),
                ),
              ],

              const SizedBox(height: 16),
              // Save / Delete actions
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                TextButton.icon(
                  onPressed: () { _emit(); widget.onSave(); widget.onTap(); },
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Save'),
                  style: TextButton.styleFrom(foregroundColor: AppTheme.primary),
                ),
                TextButton.icon(
                  onPressed: widget.onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 16),
                  label: const Text('Delete'),
                  style: TextButton.styleFrom(foregroundColor: AppTheme.destructive),
                ),
              ]),
            ]),
          ),
        ],
      ]),
    );
  }
}

// ── Small helpers ─────────────────────────────────────────────────────────────

class _EditorLabel extends StatelessWidget {
  final String text;
  const _EditorLabel(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: AppTheme.mutedForeground,
            letterSpacing: 0.3),
      );
}

class _EditorField extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final int? maxLines;
  final ValueChanged<String>? onChanged;

  const _EditorField({
    required this.controller,
    required this.hint,
    this.maxLines = 1,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.border, width: 1.5),
      ),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        style: const TextStyle(
            fontSize: 14, fontWeight: FontWeight.w600, color: AppTheme.primaryDark),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(
              color: AppTheme.mutedForeground, fontWeight: FontWeight.normal),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.all(12),
        ),
        onChanged: onChanged,
      ),
    );
  }
}

