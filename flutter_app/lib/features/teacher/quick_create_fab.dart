import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/app_theme.dart';
import 'announcement_sheet.dart';

/// Circular SpeedDial FAB at the bottom-right of the teacher dashboard.
///
/// Expands upward with four actions:
///   • Create Quiz
///   • Publish Lesson (link)
///   • Announcement
///   • New Class
///
/// Quiz / Lesson / Announcement target all classes by default.
/// When [preSelectedClass] is set (e.g. inside a class detail page),
/// only that class is used and "New Class" is hidden.
class QuickCreateFAB extends ConsumerStatefulWidget {
  final List<dynamic> classes;
  final Map<String, String>? preSelectedClass;
  final VoidCallback? onCreated;
  final VoidCallback? onNewClass;
  /// Called after a lesson or quiz is *published* from this FAB; [tab] is the
  /// tab index to switch to (1=Lessons, 2=Quizzes).  When null the caller
  /// should simply reload.
  final void Function(int tab)? onPublishedTab;

  const QuickCreateFAB({
    super.key,
    required this.classes,
    this.preSelectedClass,
    this.onCreated,
    this.onNewClass,
    this.onPublishedTab,
  });

  @override
  ConsumerState<QuickCreateFAB> createState() => _QuickCreateFABState();
}

class _QuickCreateFABState extends ConsumerState<QuickCreateFAB>
    with SingleTickerProviderStateMixin {
  late AnimationController _animCtrl;
  bool _isOpen = false;

  // 4 items — each slides/fades with a staggered delay
  static const _items = [
    ('challenge',    Icons.bolt_rounded,              'Live Challenge', Color(0xFFF59E0B)),
    ('quiz',         Icons.quiz_rounded,              'Create Quiz',    AppTheme.accentQuiz),
    ('lesson',       Icons.menu_book_rounded,         'Publish Lesson', AppTheme.accentGrammar),
    ('announcement', Icons.campaign_rounded,          'Announcement',   AppTheme.accentAnnounce),
    ('new_class',    Icons.add_circle_outline_rounded,'New Class',      AppTheme.primaryDark),
  ];

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    // Rebuild during animation so items are removed after closing
    _animCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _toggle() {
    setState(() => _isOpen = !_isOpen);
    _isOpen ? _animCtrl.forward() : _animCtrl.reverse();
  }

  void _close() {
    setState(() => _isOpen = false);
    _animCtrl.reverse();
  }

  // ── Action dispatch ──────────────────────────────────────────────────────

  Future<void> _onAction(String action) async {
    _close();

    if (action == 'challenge') {
      context.push('/teacher/challenges/new');
      return;
    }

    if (action == 'new_class') {
      widget.onNewClass?.call();
      return;
    }

    // If a pre-selected class is provided, use it directly
    if (widget.preSelectedClass != null) {
      final selected = [widget.preSelectedClass!];
      switch (action) {
        case 'quiz':
          _startQuizCreation(selected);
          break;
        case 'lesson':
          _openLessonEditor(selected);
          break;
        case 'announcement':
          _showAnnouncementDialog(selected);
          break;
      }
      return;
    }

    if (widget.classes.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Create a class first to use quick-create.')),
      );
      return;
    }

    // Use all classes by default — pass empty selection so audience_all = true
    final selected = widget.classes.map((c) => {
          'id': c['id'].toString(),
          'name': (c['name'] ?? '').toString(),
        }).toList();

    switch (action) {
      case 'quiz':
        _startQuizCreation(const []);
        break;
      case 'lesson':
        _openLessonEditor(selected);
        break;
      case 'announcement':
        _showAnnouncementDialog(selected, preSelectAll: false);
        break;
    }
  }

  // ── Quiz ─────────────────────────────────────────────────────────────────

  void _startQuizCreation(List<Map<String, String>> classes) async {
    if (classes.isEmpty) {
      final result = await context.push<Object?>('/teacher/quizzes/new');
      if (result is Map && result['published'] == true) {
        final tab = result['tab'] as int? ?? 2;
        if (widget.onPublishedTab != null) {
          widget.onPublishedTab!(tab);
        } else {
          widget.onCreated?.call();
        }
      }
      return;
    }
    final firstClassId = classes.first['id']!;
    final extraClassIds = classes.skip(1).map((c) => c['id']!).toList();

    final extraParam = extraClassIds.isNotEmpty
        ? '&extraClassIds=${extraClassIds.join(',')}'
        : '';

    // Noms séparés par | pour éviter les conflits avec les virgules dans les noms
    final classNames = classes.map((c) => c['name']!).join('|');

    final result = await context.push<Object?>(
      '/teacher/quizzes/new?classId=$firstClassId$extraParam&classNames=${Uri.encodeQueryComponent(classNames)}',
    );
    if (result is Map && result['published'] == true) {
      final tab = result['tab'] as int? ?? 2;
      if (widget.onPublishedTab != null) {
        widget.onPublishedTab!(tab);
      } else {
        widget.onCreated?.call();
      }
    }
  }

  // ── Announcement ─────────────────────────────────────────────────────────

  Future<void> _showAnnouncementDialog(
    List<Map<String, String>> classes, {
    bool preSelectAll = true,
  }) async {
    await showAnnouncementSheet(
      context,
      classes: classes,
      preSelectedIds: preSelectAll ? classes.map((c) => c['id']!).toList() : const [],
      onPosted: widget.onCreated,
    );
  }

  // ── Lesson ────────────────────────────────────────────────────────────────

  void _openLessonEditor(List<Map<String, String>> classes) async {
    final classId   = classes.first['id']!;
    final className = Uri.encodeComponent(classes.first['name'] ?? '');
    final allIds    = classes.map((c) => c['id']!).toList();
    final result = await context.push<Object?>(
      '/teacher/classes/$classId/lessons/new?className=$className',
      extra: allIds,
    );
    if (result is Map && result['published'] == true) {
      final tab = result['tab'] as int? ?? 1;
      if (widget.onPublishedTab != null) {
        widget.onPublishedTab!(tab);
      } else {
        widget.onCreated?.call();
      }
    } else if (result == true) {
      widget.onCreated?.call();
    }
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final items = widget.preSelectedClass != null
        ? _items.where((i) => i.$1 != 'new_class').toList()
        : _items;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        // Items animate individually from bottom to their position
        if (_isOpen || _animCtrl.isAnimating)
          for (int i = items.length - 1; i >= 0; i--) ...[
            _buildAnimatedItem(i, items),
            const SizedBox(height: 10),
          ],
        const SizedBox(height: 4),
        // Main circular FAB — gradient cercle
        GestureDetector(
          onTap: _toggle,
          child: Container(
            width: 58,
            height: 58,
            decoration: BoxDecoration(
              gradient: AppTheme.headerGradient,
              shape: BoxShape.circle,
              boxShadow: AppTheme.glowShadow,
            ),
            child: Center(
              child: RotationTransition(
                turns: Tween<double>(begin: 0.0, end: 0.125).animate(
                  CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut),
                ),
                child: const Icon(Icons.add, color: Colors.white, size: 28),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAnimatedItem(int index, List<(String, IconData, String, Color)> items) {
    // Stagger: item 0 (bottom-most) animates first, item 3 last
    // Each item occupies a 0.25 slice, offset by index * 0.1
    final start = index * 0.1;
    final end = (start + 0.6).clamp(0.0, 1.0);

    final slideAnim = Tween<Offset>(
      begin: const Offset(0, 1.5),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _animCtrl,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    ));

    final fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _animCtrl,
        curve: Interval(start, end, curve: Curves.easeOut),
      ),
    );

    final (action, icon, label, color) = items[index];

    return FadeTransition(
      opacity: fadeAnim,
      child: SlideTransition(
        position: slideAnim,
        child: _SpeedDialItem(
          icon: icon,
          label: label,
          color: color,
          onTap: () => _onAction(action),
        ),
      ),
    );
  }
}

// ── SpeedDial item ──────────────────────────────────────────────────────────

class _SpeedDialItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _SpeedDialItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Label chip
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x1A0288D1),
                        blurRadius: 8,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: Text(label,
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: color)),
              ),
              const SizedBox(width: 12),
              // Circular icon
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x33000000),
                        blurRadius: 6,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 22),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

