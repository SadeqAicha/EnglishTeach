import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/ai_generation_overlay.dart';
import '../../core/widgets/app_card.dart';

class QuizBuilderScreen extends ConsumerStatefulWidget {
  final String? classId;
  final List<String>? extraClassIds;
  final List<String>? classNames;

  const QuizBuilderScreen({
    super.key,
    this.classId,
    this.extraClassIds,
    this.classNames,
  });

  @override
  ConsumerState<QuizBuilderScreen> createState() => _QuizBuilderScreenState();
}

class _QuizBuilderScreenState extends ConsumerState<QuizBuilderScreen> {
  final _topicCtrl = TextEditingController();
  final _descCtrl  = TextEditingController();
  final _countCtrl = TextEditingController(text: '10');
  String _level = 'B1';
  String _qType = 'multiple_choice';
  bool _loading = false;
  bool _generatingAi = false;
  String? _error;
  String? _warning;

  static const int _maxTopic = 80;
  static const int _maxDesc  = 160;

  // ── Audience (same as lesson editor) ─────────────────────────────────────
  List<Map<String, dynamic>> _allClasses = [];
  final Set<String> _selectedClassIds = {};
  bool _audienceAll = true; // All par défaut

  String get _audienceLabel {
    if (_audienceAll) return 'All classes';
    if (_selectedClassIds.isEmpty) return 'No class';
    if (_selectedClassIds.length == 1) {
      final c = _allClasses.firstWhere(
        (c) => c['id'] == _selectedClassIds.first,
        orElse: () => {'name': ''},
      );
      return c['name'] as String? ?? '';
    }
    return '${_selectedClassIds.length} classes';
  }

  final _types = {
    'multiple_choice': 'Multiple Choice',
    'fill_in_the_blank': 'Fill in Blank',
    'true_false': 'True/False',
  };

  @override
  void initState() {
    super.initState();
    _loadClasses();
    // Pre-select from params if provided
    if (widget.classId != null) {
      _audienceAll = false;
      _selectedClassIds.add(widget.classId!);
      if (widget.extraClassIds != null) {
        _selectedClassIds.addAll(widget.extraClassIds!);
      }
    }
  }

  @override
  void dispose() {
    _topicCtrl.dispose();
    _descCtrl.dispose();
    _countCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadClasses() async {
    try {
      final resp = await ref.read(dioProvider).get('/classes/');
      final list = resp.data as List;
      setState(() {
        _allClasses = list.map((c) => {
          'id': c['id'].toString(),
          'name': c['name'] as String? ?? '',
          'student_count': c['student_count'] ?? 0,
        }).toList();
      });
    } catch (_) {}
  }

  // ── Pickers ───────────────────────────────────────────────────────────────

  void _pickClass(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          builder: (_, scroll) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            child: Column(children: [
              Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                    color: AppTheme.border,
                    borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 14),
              const Text('Choose audience',
                  style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryDark)),
              const SizedBox(height: 14),
              Expanded(
                child: ListView(
                  controller: scroll,
                  children: [
                    // ALL toggle
                    GestureDetector(
                      onTap: () => setS(() => _audienceAll = !_audienceAll),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: _audienceAll
                              ? AppTheme.surfaceSuccess
                              : AppTheme.surfaceAlt,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: _audienceAll
                                ? AppTheme.success
                                : AppTheme.border,
                            width: 1.5,
                          ),
                        ),
                        child: Row(children: [
                          Container(
                            width: 34, height: 34,
                            decoration: BoxDecoration(
                              color: _audienceAll
                                  ? AppTheme.success
                                  : AppTheme.successSoft,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Icon(Icons.groups_rounded,
                                color: _audienceAll
                                    ? Colors.white
                                    : AppTheme.success,
                                size: 18),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('All classes',
                                    style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.primaryDark)),
                                Text('Including future classes',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: AppTheme.mutedForeground)),
                              ],
                            ),
                          ),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 22, height: 22,
                            decoration: BoxDecoration(
                              color: _audienceAll
                                  ? AppTheme.success
                                  : Colors.transparent,
                              border: Border.all(
                                color: _audienceAll
                                    ? AppTheme.success
                                    : AppTheme.border,
                                width: 2,
                              ),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: _audienceAll
                                ? const Icon(Icons.check_rounded,
                                    color: Colors.white, size: 14)
                                : null,
                          ),
                        ]),
                      ),
                    ),

                    // Divider
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text('or choose classes',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey.shade500)),
                        ),
                        const Expanded(child: Divider()),
                      ]),
                    ),

                    // Individual classes
                    for (final c in _allClasses)
                      GestureDetector(
                        onTap: () => setS(() {
                          _audienceAll = false;
                          final id = c['id'] as String;
                          if (_selectedClassIds.contains(id)) {
                            _selectedClassIds.remove(id);
                          } else {
                            _selectedClassIds.add(id);
                          }
                        }),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: _selectedClassIds.contains(c['id'])
                                ? AppTheme.secondary
                                : AppTheme.surfaceAlt,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _selectedClassIds.contains(c['id'])
                                  ? AppTheme.primary
                                  : AppTheme.border,
                              width: 1.5,
                            ),
                          ),
                          child: Row(children: [
                            Container(
                              width: 34, height: 34,
                              decoration: BoxDecoration(
                                color: _selectedClassIds.contains(c['id'])
                                    ? AppTheme.primary
                                    : AppTheme.surfaceAltAccent,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(Icons.class_rounded,
                                  color: _selectedClassIds.contains(c['id'])
                                      ? Colors.white
                                      : AppTheme.primary,
                                  size: 16),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(c['name'] as String,
                                      style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.primaryDark)),
                                  Text('${c['student_count']} students',
                                      style: const TextStyle(
                                          fontSize: 11,
                                          color: AppTheme.mutedForeground)),
                                ],
                              ),
                            ),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 22, height: 22,
                              decoration: BoxDecoration(
                                color: _selectedClassIds.contains(c['id'])
                                    ? AppTheme.primary
                                    : Colors.transparent,
                                border: Border.all(
                                  color: _selectedClassIds.contains(c['id'])
                                      ? AppTheme.primary
                                      : AppTheme.border,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: _selectedClassIds.contains(c['id'])
                                  ? const Icon(Icons.check_rounded,
                                      color: Colors.white, size: 14)
                                  : null,
                            ),
                          ]),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    setState(() {}); // refresh parent
                    Navigator.pop(ctx);
                  },
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(50)),
                  ),
                  child: const Text('Done',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  // ignore: unused_element
  void _pickLevel(BuildContext context) {
    final levels = ['A1', 'A2', 'B1', 'B2', 'C1', 'C2'];
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4,
              decoration: BoxDecoration(
                  color: AppTheme.border, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          const Text('Level', style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 10, children: levels.map((l) {
            final selected = l == _level;
            return GestureDetector(
              onTap: () { setState(() => _level = l); Navigator.pop(context); },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                decoration: BoxDecoration(
                  gradient: selected ? AppTheme.headerGradient : null,
                  color: selected ? null : AppTheme.secondary,
                  borderRadius: BorderRadius.circular(50),
                ),
                child: Text(l, style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: selected ? Colors.white : AppTheme.primaryDark)),
              ),
            );
          }).toList()),
        ]),
      ),
    );
  }

  void _pickType(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4,
              decoration: BoxDecoration(
                  color: AppTheme.border, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          const Text('Question Type', style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
          const SizedBox(height: 14),
          ..._types.entries.map((e) {
            final selected = e.key == _qType;
            return GestureDetector(
              onTap: () { setState(() => _qType = e.key); Navigator.pop(context); },
              child: Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                decoration: BoxDecoration(
                  gradient: selected ? AppTheme.headerGradient : null,
                  color: selected ? null : AppTheme.secondary,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(e.value, style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                    color: selected ? Colors.white : AppTheme.primaryDark)),
              ),
            );
          }),
        ]),
      ),
    );
  }

  void _pickCount(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 36, height: 4,
              decoration: BoxDecoration(
                  color: AppTheme.border, borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          const Text('Number of questions', style: TextStyle(
              fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 10,
            children: [5, 10, 15, 20, 30, 50].map((n) {
              final selected = (int.tryParse(_countCtrl.text) ?? 10) == n;
              return GestureDetector(
                onTap: () { setState(() => _countCtrl.text = '$n'); Navigator.pop(context); },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  decoration: BoxDecoration(
                    gradient: selected ? AppTheme.headerGradient : null,
                    color: selected ? null : AppTheme.secondary,
                    borderRadius: BorderRadius.circular(50),
                  ),
                  child: Text('$n', style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: selected ? Colors.white : AppTheme.primaryDark)),
                ),
              );
            }).toList(),
          ),
        ]),
      ),
    );
  }

  // ── API calls ─────────────────────────────────────────────────────────────

  List<String> get _targetClassIds {
    if (_audienceAll) return _allClasses.map((c) => c['id'] as String).toList();
    return _selectedClassIds.toList();
  }

  Future<void> _generate() async {
    if (_topicCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Enter a topic first');
      return;
    }
    setState(() { _loading = true; _generatingAi = true; _error = null; _warning = null; });
    try {
      final dio = ref.read(dioProvider);
      final ids = _audienceAll ? <String>[] : _targetClassIds;
      final data = <String, dynamic>{
        'topic': _topicCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'level': _level,
        'question_type': _qType,
        'question_count': int.tryParse(_countCtrl.text) ?? 10,
        'audience_all': _audienceAll,
        if (!_audienceAll && ids.isNotEmpty) 'class_ids': ids,
        if (!_audienceAll && ids.isEmpty && widget.classId != null)
          'class_id': widget.classId,
      };
      final resp = await dio.post('/quizzes/generate/', data: data);
      final quizId = resp.data['quiz_id'] as String;

      if (resp.data['warning'] != null) {
        setState(() => _warning = resp.data['warning'] as String);
      }

      if (mounted) {
        final result = await context.push<Object?>('/teacher/quizzes/$quizId/edit');
        if (result == true && mounted) {
          if (widget.classId != null) {
            context.pop(<String, dynamic>{'published': true, 'tab': 2});
          } else {
            context.go('/teacher/lessons?tab=quiz');
          }
        }
      }
    } on DioException catch (e) {
      setState(() => _error = e.response?.statusCode == 503
          ? 'AI unavailable. Use "Create Manually".'
          : e.response?.data?['detail'] as String? ?? 'Generation failed.');
    } finally {
      if (mounted) setState(() { _loading = false; _generatingAi = false; });
    }
  }

  Future<void> _createManually() async {
    if (_topicCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Enter a topic first.');
      return;
    }
    setState(() { _loading = true; _error = null; });
    try {
      final dio = ref.read(dioProvider);
      final ids = _audienceAll ? <String>[] : _targetClassIds;
      if (!_audienceAll && ids.isEmpty && widget.classId == null) {
        setState(() => _error = 'Select a class first.');
        return;
      }
      final payload = {
        'title': _topicCtrl.text.trim(),
        'topic': _topicCtrl.text.trim(),
        'description': _descCtrl.text.trim(),
        'level': _level,
        'question_type': _qType,
        'audience_all': _audienceAll,
        if (!_audienceAll)
          'class_ids': ids.isNotEmpty ? ids : [widget.classId!],
      };
      final resp = await dio.post('/quizzes/', data: payload);
      final quizId = resp.data['id'] as String;
      if (mounted) {
        final result = await context.push<Object?>('/teacher/quizzes/$quizId/edit');
        if (result == true && mounted) {
          if (widget.classId != null) {
            context.pop(<String, dynamic>{'published': true, 'tab': 2});
          } else {
            context.go('/teacher/lessons?tab=quiz');
          }
        }
      }
    } on DioException catch (e) {
      setState(() => _error = e.response?.data?['detail'] as String? ?? 'Failed to create quiz.');
    } finally {
      if (mounted) setState(() { _loading = false; _generatingAi = false; });
    }
  }

  Future<void> _onBack() async {
    if (_topicCtrl.text.trim().isEmpty && _descCtrl.text.trim().isEmpty) {
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Discard quiz?'),
        content: const Text('This quiz has not been created yet. Discard your inputs?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(children: [
        Column(children: [

        // ── Header gradient ───────────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(20, topPad + 20, 20, 24),
          decoration: BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: const BorderRadius.only(
              bottomLeft: Radius.circular(32),
              bottomRight: Radius.circular(32),
            ),
            boxShadow: AppTheme.elevatedShadow,
          ),
          child: Row(children: [
            GestureDetector(
              onTap: _onBack,
              child: Container(
                width: 38, height: 38,
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(28),
                  borderRadius: BorderRadius.circular(50),
                  border: Border.all(color: Colors.white.withAlpha(50)),
                ),
                child: const Icon(Icons.arrow_back_rounded,
                    color: Colors.white, size: 20),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Create Quiz',
                    style: TextStyle(
                        color: Colors.white, fontSize: 20,
                        fontWeight: FontWeight.bold, letterSpacing: -0.4),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                SizedBox(height: 2),
                Text('AI or manual — your choice',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                    maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),

        // ── Body ──────────────────────────────────────────────────────────
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 40),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [

              // ── Card style lesson editor ──────────────────────────────
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: AppTheme.headerGradient,
                  borderRadius: BorderRadius.circular(28),
                  boxShadow: AppTheme.elevatedShadow,
                ),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

                  // Chips row
                  Wrap(spacing: 6, runSpacing: 6, children: [

                    // Audience chip — cliquable
                    GestureDetector(
                      onTap: () => _pickClass(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: _audienceAll
                              ? Colors.white.withAlpha(60)
                              : Colors.white.withAlpha(50),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                              color: Colors.white.withAlpha(70)),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(
                            _audienceAll
                                ? Icons.groups_rounded
                                : Icons.class_rounded,
                            size: 12, color: Colors.white),
                          const SizedBox(width: 4),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 160),
                            child: Text(_audienceLabel,
                                style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                          const SizedBox(width: 3),
                          const Icon(Icons.expand_more_rounded,
                              size: 13, color: Colors.white70),
                        ]),
                      ),
                    ),

                    // Type chip
                    _GradientChip(
                      label: _types[_qType] ?? _qType,
                      onTap: () => _pickType(context),
                    ),

                    // Count chip
                    _GradientChip(
                      label: '${int.tryParse(_countCtrl.text) ?? 10} Q',
                      icon: Icons.format_list_numbered_rounded,
                      onTap: () => _pickCount(context),
                    ),
                  ]),

                  // Topic field + compteur
                  const SizedBox(height: 18),
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      TextField(
                        controller: _topicCtrl,
                        maxLength: _maxTopic,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                          letterSpacing: -0.3,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Quiz topic…',
                          hintStyle: TextStyle(
                              color: Colors.white38,
                              fontSize: 24,
                              fontWeight: FontWeight.w900),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                          isDense: true,
                          counterText: '',
                        ),
                        maxLines: null,
                        minLines: 1,
                        onChanged: (_) => setState(() => _error = null),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _topicCtrl,
                        builder: (_, v, __) => Text(
                          '${v.text.length}/$_maxTopic',
                          style: TextStyle(
                            color: v.text.length >= _maxTopic
                                ? Colors.orangeAccent
                                : Colors.white.withAlpha(80),
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),

                  // Description field + compteur
                  const SizedBox(height: 10),
                  Stack(
                    alignment: Alignment.bottomRight,
                    children: [
                      TextField(
                        controller: _descCtrl,
                        maxLength: _maxDesc,
                        maxLines: null,
                        minLines: 1,
                        style: TextStyle(
                          color: Colors.white.withAlpha(210),
                          fontSize: 13,
                          height: 1.5,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Short description (optional)…',
                          hintStyle: TextStyle(
                              color: Colors.white.withAlpha(80), fontSize: 13),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: UnderlineInputBorder(
                            borderSide: BorderSide(
                                color: Colors.white.withAlpha(100), width: 1),
                          ),
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                          isDense: true,
                          counterText: '',
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _descCtrl,
                        builder: (_, v, __) => v.text.isEmpty
                            ? const SizedBox.shrink()
                            : Text(
                                '${v.text.length}/$_maxDesc',
                                style: TextStyle(
                                  color: v.text.length >= _maxDesc
                                      ? Colors.orangeAccent
                                      : Colors.white.withAlpha(70),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ],
                  ),
                ]),
              ),

              const SizedBox(height: 20),

              // Error banner
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: AppTheme.destructiveSoft,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                        color: AppTheme.destructive.withAlpha(60)),
                  ),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(_error!,
                        style: const TextStyle(
                            color: AppTheme.destructive,
                            fontWeight: FontWeight.w600)),
                    if (_error!.contains('unavailable') ||
                        _error!.contains('AI'))
                      TextButton(
                          onPressed: _createManually,
                          child: const Text('Create Manually instead')),
                  ]),
                ),
              ],

              // Warning banner
              if (_warning != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: AppTheme.warningBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(_warning!,
                      style: const TextStyle(
                          color: AppTheme.warningForeground, fontSize: 13)),
                ),
              ],

              // Generate button
              HeroButton(
                label: _loading ? 'Generating…' : 'Generate with AI',
                icon: Icons.auto_awesome,
                loading: _loading,
                onPressed: _generate,
              ),
              const SizedBox(height: 12),

              // Manual button
              OutlinedButton.icon(
                onPressed: _loading ? null : _createManually,
                icon: const Icon(Icons.edit_rounded),
                label: const Text('Create Manually'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(50)),
                ),
              ),
            ]),
          ),
        ),
      ]),
        if (_generatingAi)
          Positioned.fill(
            child: AiGenerationOverlay(
              kind: AiGenerationKind.quiz,
              topic: _topicCtrl.text.trim(),
              badgeText: '${_countCtrl.text.trim().isEmpty ? '10' : _countCtrl.text.trim()} Qs',
            ),
          ),
      ]),
      ),
    );
  }
}

// ── _GradientChip ─────────────────────────────────────────────────────────────

class _GradientChip extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool white;
  final VoidCallback? onTap;

  const _GradientChip({
    required this.label,
    this.icon,
    // ignore: unused_element_parameter
    this.white = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: white ? Colors.white : Colors.white.withAlpha(50),
          borderRadius: BorderRadius.circular(20),
          border: white
              ? null
              : Border.all(color: Colors.white.withAlpha(60)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 12,
                color: white ? AppTheme.primaryDark : Colors.white),
            const SizedBox(width: 4),
          ],
          Text(label,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: white ? AppTheme.primaryDark : Colors.white)),
          const SizedBox(width: 3),
          Icon(Icons.expand_more_rounded,
              size: 13,
              color: white ? AppTheme.primaryDark : Colors.white70),
        ]),
      ),
    );
  }
}

