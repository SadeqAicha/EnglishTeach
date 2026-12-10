import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';

class StudentProfileScreen extends ConsumerStatefulWidget {
  final String studentId;
  final String classId;
  const StudentProfileScreen({
    super.key,
    required this.studentId,
    required this.classId,
  });

  @override
  ConsumerState<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends ConsumerState<StudentProfileScreen> {
  Map<String, dynamic>? _student;
  List _submissions = [];
  bool _loading = true;
  String? _errorMsg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _errorMsg = null; });
    final dio = ref.read(dioProvider);
    try {
      final results = await Future.wait([
        dio.get('/classes/${widget.classId}/students/${widget.studentId}/'),
        dio.get('/classes/${widget.classId}/students/${widget.studentId}/submissions/'),
      ]);
      setState(() {
        _student    = results[0].data;
        _submissions = results[1].data is List
            ? results[1].data
            : (results[1].data['results'] ?? results[1].data);
        _loading    = false;
      });
    } catch (e) {
      setState(() { _loading = false; _errorMsg = e.toString(); });
    }
  }

  Future<void> _removeStudent() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Remove Student'),
        content: Text(
          'Remove ${_student?['display_name'] ?? 'this student'} from the class?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await ref.read(dioProvider).delete(
      '/classes/${widget.classId}/students/',
      data: {'student_id': widget.studentId},
    );
    if (mounted) context.pop(true); // return true → caller refreshes
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;
    final name   = _student?['display_name'] as String? ?? '';
    final email  = _student?['email'] as String? ?? '';
    final enrolledAt = _formatDate(_student?['enrolled_at'] as String?);
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Column(children: [
        // ── Header ───────────────────────────────────────────
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(20, topPad + 12, 20, 32),
          decoration: const BoxDecoration(
            gradient: AppTheme.headerGradient,
            borderRadius: BorderRadius.only(
              bottomLeft: Radius.circular(32),
              bottomRight: Radius.circular(32),
            ),
          ),
          child: Column(children: [
            Row(children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: Colors.white, size: 20),
                onPressed: () => context.pop(),
              ),
              const Spacer(),
              if (_student != null)
                IconButton(
                  icon: const Icon(Icons.person_remove_outlined, color: Colors.white),
                  tooltip: 'Remove from class',
                  onPressed: _removeStudent,
                ),
            ]),
            const SizedBox(height: 8),
            CircleAvatar(
              radius: 40,
              backgroundColor: Colors.white,
              child: Text(
                initial,
                style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              name,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold),
            ),
            if (email.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(email,
                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
            ],
            if (enrolledAt != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(40),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.calendar_today_rounded,
                      color: Colors.white70, size: 13),
                  const SizedBox(width: 6),
                  Text('Joined $enrolledAt',
                      style: const TextStyle(color: Colors.white, fontSize: 12)),
                ]),
              ),
            ],
          ]),
        ),

        // ── Body ─────────────────────────────────────────────
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _errorMsg != null
                  ? ErrorBanner(message: _errorMsg!, onRetry: _load)
                  : _buildBody(email),
        ),
      ]),
    );
  }

  Widget _buildBody(String email) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        // Info card
        AppCard(
          child: Column(children: [
            _InfoRow(
              icon: Icons.email_outlined,
              label: 'Email',
              value: email.isNotEmpty ? email : '—',
            ),
            const Divider(height: 1),
            _InfoRow(
              icon: Icons.school_rounded,
              label: 'Role',
              value: 'Student',
            ),
          ]),
        ),

        if (_submissions.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text(
            'Quiz Submissions',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppTheme.primaryDark),
          ),
          const SizedBox(height: 10),
          ..._submissions.map((s) => _SubmissionCard(submission: s)),
        ] else ...[
          const SizedBox(height: 40),
          Center(
            child: Column(children: [
              const Icon(Icons.quiz_outlined, size: 56, color: AppTheme.emptyIcon),
              const SizedBox(height: 12),
              Text(
                'No quiz submissions yet',
                style: const TextStyle(color: Colors.grey, fontSize: 14),
              ),
            ]),
          ),
        ],
      ],
    );
  }

  String? _formatDate(String? iso) {
    if (iso == null) return null;
    try {
      final dt = DateTime.parse(iso).toLocal();
      final months = [
        'Jan','Feb','Mar','Apr','May','Jun',
        'Jul','Aug','Sep','Oct','Nov','Dec'
      ];
      return '${months[dt.month - 1]} ${dt.day}, ${dt.year}';
    } catch (_) {
      return null;
    }
  }
}

// ── Info row ──────────────────────────────────────────────────────────────────

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label, value;
  const _InfoRow({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
      child: Row(children: [
        Icon(icon, color: AppTheme.primaryDark, size: 22),
        const SizedBox(width: 14),
        Text(label,
            style: const TextStyle(color: Colors.grey, fontSize: 14)),
        const Spacer(),
        Text(value,
            style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 14,
                color: AppTheme.primaryDark)),
      ]),
    );
  }
}

// ── Submission card ───────────────────────────────────────────────────────────

class _SubmissionCard extends StatelessWidget {
  final Map<String, dynamic> submission;
  const _SubmissionCard({required this.submission});

  @override
  Widget build(BuildContext context) {
    final score   = submission['score'] as num?;
    final total   = submission['total_points'] as num?;
    final title   = submission['quiz_title'] as String? ?? 'Quiz';
    final pct     = (score != null && total != null && total > 0)
        ? (score / total * 100).round()
        : null;
    final color   = pct == null
        ? Colors.grey
        : pct >= 70
            ? AppTheme.scoreHigh
            : pct >= 40
                ? Colors.orange
                : Colors.red;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Row(children: [
          Container(
            width: 46, height: 46,
            decoration: BoxDecoration(
              color: color.withAlpha(20),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(Icons.quiz_rounded, color: color, size: 24),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                      color: AppTheme.primaryDark)),
              if (score != null && total != null) ...[
                const SizedBox(height: 4),
                Text('$score / $total pts',
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ],
            ]),
          ),
          if (pct != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: color.withAlpha(20),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '$pct%',
                style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 13),
              ),
            ),
        ]),
      ),
    );
  }
}
