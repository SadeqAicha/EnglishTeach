import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

class ClassStudentsScreen extends ConsumerStatefulWidget {
  final String classId;
  final bool readOnly;
  const ClassStudentsScreen({
    super.key,
    required this.classId,
    this.readOnly = false,
  });

  @override
  ConsumerState<ClassStudentsScreen> createState() => _ClassStudentsScreenState();
}

class _ClassStudentsScreenState extends ConsumerState<ClassStudentsScreen> {
  List _students = [];
  bool _loading = true;
  String? _error;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final resp = await ref.read(dioProvider).get('/classes/${widget.classId}/students/');
      final data = resp.data;
      setState(() {
        _students = data is List ? data : (data['results'] ?? data);
        _loading = false;
      });
    } catch (e) {
      setState(() { _loading = false; _error = e.toString(); });
    }
  }

  Future<void> _removeStudent(Map<String, dynamic> student) async {
    final name = student['display_name'] as String? ?? 'this student';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Remove Student'),
        content: Text('Remove $name from the class?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref.read(dioProvider).delete(
        '/classes/${widget.classId}/students/',
        data: {'student_id': student['student_id']?.toString() ?? student['id']?.toString()},
      );
      _load();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to remove student'), backgroundColor: Colors.red),
        );
      }
    }
  }

  List get _filtered {
    if (_search.isEmpty) return _students;
    final q = _search.toLowerCase();
    return _students.where((s) {
      final name = (s['display_name'] as String? ?? '').toLowerCase();
      final email = (s['email'] as String? ?? '').toLowerCase();
      return name.contains(q) || email.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final filtered = _filtered;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Header ─────────────────────────────────────────────────────────
        Container(
          padding: EdgeInsets.fromLTRB(8, topPad + 8, 20, 20),
          decoration: const BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(28),
              bottomRight: Radius.circular(28),
            ),
          ),
          child: Row(children: [
            IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
              onPressed: () => context.pop(),
            ),
            const Expanded(
              child: Text(
                'Students',
                style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(30),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.people_rounded, color: Colors.white, size: 16),
                const SizedBox(width: 6),
                Text(
                  '${_students.length}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ]),
            ),
          ]),
        ),

        // ── Search bar ──────────────────────────────────────────────────────
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Container(
            height: 46,
            decoration: BoxDecoration(
              color: AppTheme.secondary,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: TextField(
              onChanged: (v) => setState(() => _search = v),
              style: const TextStyle(
                color: AppTheme.primaryDark,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                hintText: 'Search by name or email...',
                hintStyle: TextStyle(
                  color: Colors.grey.shade400,
                  fontSize: 14,
                  fontWeight: FontWeight.normal,
                ),
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: AppTheme.primaryDark,
                  size: 20,
                ),
                suffixIcon: _search.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18, color: Colors.grey),
                        onPressed: () => setState(() => _search = ''),
                      )
                    : null,
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ),

        // ── List ────────────────────────────────────────────────────────────
        Expanded(
          child: _loading
              ? const LoadingCenter()
              : _error != null
                  ? ErrorBanner(message: _error!, onRetry: _load)
                  : filtered.isEmpty
                      ? Center(
                          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Icon(
                              _search.isEmpty
                                  ? Icons.people_outline_rounded
                                  : Icons.search_off_rounded,
                              size: 64,
                              color: AppTheme.emptyIcon,
                            ),
                            const SizedBox(height: 16),
                            Text(
                              _search.isEmpty ? 'No students yet' : 'No results for "$_search"',
                              style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.mutedForeground)),
                            if (_search.isEmpty) ...[
                              const SizedBox(height: 8),
                              const Text(
                                'Share the class code so students can join',
                                style: TextStyle(color: Colors.grey, fontSize: 13),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ]),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView.separated(
                            padding: const EdgeInsets.all(16),
                            itemCount: filtered.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final s = filtered[i];
                              final name = s['display_name'] as String? ?? '';
                              final email = s['email'] as String? ?? '';
                              final studentId = s['student_id']?.toString() ?? s['id']?.toString() ?? '';
                              final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

                              return AppCard(
                                onTap: widget.readOnly
                                    ? null
                                    : () async {
                                        await context.push(
                                          '/teacher/classes/${widget.classId}/students/$studentId',
                                        );
                                        _load();
                                      },
                                child: Row(children: [
                                  // Avatar
                                  CircleAvatar(
                                    radius: 24,
                                    backgroundColor: AppTheme.primaryDark.withAlpha(20),
                                    child: Text(
                                      initial,
                                      style: const TextStyle(
                                        color: AppTheme.primaryDark,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 18,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Text(
                                        name,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: AppTheme.primaryDark,
                                        ),
                                      ),
                                      if (email.isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          email,
                                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                                        ),
                                      ],
                                    ]),
                                  ),
                                  if (!widget.readOnly)
                                    PopupMenuButton<String>(
                                      icon: const Icon(Icons.more_vert, color: Colors.grey, size: 20),
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(
                                          value: 'profile',
                                          child: Row(children: [
                                            Icon(Icons.person_outline_rounded, size: 18, color: AppTheme.primaryDark),
                                            SizedBox(width: 8),
                                            Text('View Profile'),
                                          ]),
                                        ),
                                        const PopupMenuItem(
                                          value: 'remove',
                                          child: Row(children: [
                                            Icon(Icons.person_remove_outlined, size: 18, color: Colors.red),
                                            SizedBox(width: 8),
                                            Text('Remove', style: TextStyle(color: Colors.red)),
                                          ]),
                                        ),
                                      ],
                                      onSelected: (v) async {
                                        if (v == 'profile') {
                                          await context.push(
                                            '/teacher/classes/${widget.classId}/students/$studentId',
                                          );
                                          _load();
                                        } else if (v == 'remove') {
                                          _removeStudent(s as Map<String, dynamic>);
                                        }
                                      },
                                    ),
                                ]),
                              );
                            },
                          ),
                        ),
        ),
      ]),
    );
  }
}
