import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_dropdown.dart';
import '../../core/widgets/active_challenge_banner.dart';
import '../../core/widgets/content_cards.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';
import '../../core/cache/app_cache.dart';
import '../../core/providers/badge_providers.dart';
import 'quick_create_fab.dart';
import 'announcement_sheet.dart';
import '../../features/shared/quiz_detail_screen.dart';

class ClassDetailScreen extends ConsumerStatefulWidget {
  final String classId;
  const ClassDetailScreen({super.key, required this.classId});
  @override
  ConsumerState<ClassDetailScreen> createState() => _ClassDetailScreenState();
}

class _ClassDetailScreenState extends ConsumerState<ClassDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  Map<String, dynamic>? _cls;
  List _materials = [], _announcements = [], _quizzes = [], _students = [], _lessons = [];
  bool _loading = true;
  String? _errorMsg;

  String get _cacheKey => 'teacher_class_${widget.classId}';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    final cached = AppCache.get<Map<String, dynamic>>(_cacheKey);
    if (cached != null) {
      _cls           = cached['cls'] as Map<String, dynamic>?;
      _materials     = cached['materials'] as List? ?? [];
      _announcements = cached['announcements'] as List? ?? [];
      _quizzes       = cached['quizzes'] as List? ?? [];
      _students      = cached['students'] as List? ?? [];
      _lessons       = cached['lessons'] as List? ?? [];
      _loading       = false;
      _load(silent: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _cls == null) setState(() => _loading = true);
    final dio = ref.read(dioProvider);
    final id = widget.classId;
    try {
      final results = await Future.wait([
        dio.get('/classes/$id/'),
        dio.get('/classes/$id/materials/'),
        dio.get('/classes/$id/announcements/'),
        dio.get('/classes/$id/quizzes/'),
        dio.get('/classes/$id/students/'),
        dio.get('/classes/$id/lessons/'),
      ]);
      final cls = results[0].data as Map<String, dynamic>?;
      final materials = (results[1].data is List
          ? results[1].data
          : (results[1].data['results'] ?? results[1].data)) as List;
      final announcements = (results[2].data is List
          ? results[2].data
          : (results[2].data['results'] ?? results[2].data)) as List;
      final quizzes = (results[3].data is List
          ? results[3].data
          : (results[3].data['results'] ?? results[3].data)) as List;
      final students = (results[4].data is List
          ? results[4].data
          : (results[4].data['results'] ?? results[4].data)) as List;
      final lessons = (results[5].data is List
          ? results[5].data
          : (results[5].data['results'] ?? results[5].data)) as List;

      AppCache.set(_cacheKey, {
        'cls': cls,
        'materials': materials,
        'announcements': announcements,
        'quizzes': quizzes,
        'students': students,
        'lessons': lessons,
      });

      if (!mounted) return;
      setState(() {
        _cls           = cls;
        _materials     = materials;
        _announcements = announcements;
        _quizzes       = quizzes;
        _students      = students;
        _lessons       = lessons;
        _loading       = false;
        _errorMsg      = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_cls == null) _errorMsg = e.toString();
      });
    }
  }

  // ignore: unused_element
  Future<void> _deleteClass() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Class'),
        content: const Text('All students will be removed from this class. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await ref.read(dioProvider).delete('/classes/${widget.classId}/');
    if (mounted) context.go('/teacher/dashboard');
  }

  // ignore: unused_element
  void _showManageSheet() {
    // Replaced by ClassSettingsScreen — navigation handled in header button
  }

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(children: [
        Column(children: [
          _buildHeader(topPad),
          _buildTabBar(),
          // -- Active challenge banner --------------------------------------
          Consumer(builder: (ctx, ref, _) {
            final challengeAsync = ref.watch(activeChallengeProvider);
            return challengeAsync.whenOrNull(
                  data: (challenge) {
                    if (challenge == null) return const SizedBox.shrink();
                    final cid = challenge['class_id']?.toString();
                    if (cid != null && cid.isNotEmpty && cid != widget.classId) {
                      return const SizedBox.shrink();
                    }
                    return ActiveChallengeBanner(
                      challenge: challenge,
                      isTeacher: true,
                    );
                  },
                ) ??
                const SizedBox.shrink();
          }),
          Expanded(
            child: _loading
                ? const LoadingCenter()
                : _errorMsg != null
                    ? ErrorBanner(message: _errorMsg!, onRetry: _load)
                    : TabBarView(controller: _tabCtrl, children: [
                    _AnnouncementsTab(
                      announcements: _announcements,
                      materials: _materials,
                      classId: widget.classId,
                      onRefresh: _load,
                    ),
                    _LessonsTab(
                      lessons: _lessons,
                      classId: widget.classId,
                      className: _cls?['name'] as String? ?? '',
                      onRefresh: _load,
                    ),
                    _QuizzesTab(
                      quizzes: _quizzes,
                      classId: widget.classId,
                      onRefresh: _load,
                    ),
                  ]),
          ),
        ]),
        if (_cls != null)
          Positioned(
            bottom: MediaQuery.of(context).padding.bottom + 16,
            right: 16,
            child: QuickCreateFAB(
              classes: [_cls!],
              preSelectedClass: {
                'id': widget.classId,
                'name': (_cls!['name'] ?? '').toString(),
              },
              onCreated: _load,
              onPublishedTab: (tab) {
                if (mounted) _tabCtrl.animateTo(tab);
                _load();
              },
            ),
          ),
      ]),
    );
  }

  Widget _buildHeader(double topPad) {
    final cls       = _cls ?? {};
    final name      = cls['name'] as String? ?? '';
    final classCode = cls['class_code'] as String? ?? '';

    return Container(
      padding: EdgeInsets.fromLTRB(20, topPad + 12, 20, 24),
      decoration: const BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(32),
          bottomRight: Radius.circular(32),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Top bar: back + actions
        Row(children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
            onPressed: () => context.pop(),
          ),
          const Spacer(),
          IconButton(
            icon: const Icon(Icons.settings_outlined, color: Colors.white),
            tooltip: 'Manage class',
            onPressed: () async {
              await context.push('/teacher/classes/${widget.classId}/settings');
              _load();
            },
          ),
        ]),
        const SizedBox(height: 4),
        Text(name,
            style: const TextStyle(
                color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold, height: 1.2)),
        const SizedBox(height: 16),
        // Students + class code row
        Row(children: [
          Expanded(
            child: GestureDetector(
              onTap: () async {
                await context.push('/teacher/classes/${widget.classId}/students-list');
                _load();
              },
              child: Row(children: [
                _StudentAvatarStack(students: _students),
                const SizedBox(width: 10),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${_students.length} student${_students.length != 1 ? "s" : ""}',
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const Text(
                    'Tap to view all',
                    style: TextStyle(color: Colors.white60, fontSize: 11),
                  ),
                ]),
              ]),
            ),
          ),
          if (classCode.isNotEmpty)
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: classCode));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Code "$classCode" copied!'),
                    duration: const Duration(seconds: 2),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(30),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withAlpha(60)),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.key_rounded, color: Colors.white, size: 14),
                  const SizedBox(width: 6),
                  Text(
                    classCode,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.5),
                  ),
                  const SizedBox(width: 6),
                  const Icon(Icons.copy_rounded, color: Colors.white60, size: 13),
                ]),
              ),
            ),
        ]),
      ]),
    );
  }
  Widget _buildTabBar() {
    return Container(
      color: Colors.white,
      child: TabBar(
        controller: _tabCtrl,
        isScrollable: true,
        tabAlignment: TabAlignment.center,
        labelColor: AppTheme.primaryDark,
        unselectedLabelColor: Colors.grey,
        indicatorColor: AppTheme.primaryDark,
        indicatorWeight: 3,
        labelStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        tabs: [
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.campaign_rounded, size: 16),
              const SizedBox(width: 5),
              Text('Posts (${_announcements.length})'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.menu_book_rounded, size: 16),
              const SizedBox(width: 5),
              Text('Lessons (${_lessons.length})'),
            ]),
          ),
          Tab(
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.quiz_outlined, size: 16),
              const SizedBox(width: 5),
              Text('Quizzes (${_quizzes.length})'),
            ]),
          ),
        ],
      ),
    );
  }

  // ignore: unused_element
  Future<void> _showUploadMaterialSheet() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _UploadMaterialSheet(classId: widget.classId),
    );
    if (result == true) _load();
  }

  // ignore: unused_element
  Future<void> _showAnnounceDialog() async {
    await showAnnouncementSheet(
      context,
      classes: _cls != null ? [_cls!] : [],
      preSelectedIds: [widget.classId],
      onPosted: () {
        // Switch to Posts tab (index 0) then reload
        if (mounted) _tabCtrl.animateTo(0);
        _load();
      },
    );
  }
}


// -- Loading center ------------------------------------------------------------

class LoadingCenter extends StatelessWidget {
  const LoadingCenter({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

// -- Student avatar stack ------------------------------------------------------

class _StudentAvatarStack extends StatelessWidget {
  final List students;
  const _StudentAvatarStack({required this.students});

  @override
  Widget build(BuildContext context) {
    final shown = students.take(4).toList();
    return SizedBox(
      width: 20.0 + shown.length * 20.0,
      height: 36,
      child: Stack(
        children: shown.asMap().entries.map((e) {
          final i = e.key;
          final s = e.value as Map<String, dynamic>;
          final name = (s['username'] ?? s['email'] ?? '?').toString();
          return Positioned(
            left: i * 20.0,
            child: CircleAvatar(
              radius: 18,
              backgroundColor: Colors.white.withAlpha(60),
              child: Text(
                name[0].toUpperCase(),
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

// -- Empty state ---------------------------------------------------------------

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final String hint;
  const _EmptyState({required this.icon, required this.message, required this.hint});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 56, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Text(message,
              style: const TextStyle(
                  fontSize: 16, fontWeight: FontWeight.bold, color: Colors.grey)),
          const SizedBox(height: 8),
          Text(hint,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.grey)),
        ]),
      ),
    );
  }
}

// -- Upload material sheet -----------------------------------------------------

class _UploadMaterialSheet extends ConsumerStatefulWidget {
  final String classId;
  const _UploadMaterialSheet({required this.classId});
  @override
  ConsumerState<_UploadMaterialSheet> createState() =>
      _UploadMaterialSheetState();
}

class _UploadMaterialSheetState extends ConsumerState<_UploadMaterialSheet> {
  final _titleCtrl = TextEditingController();
  final _urlCtrl   = TextEditingController();
  String _type     = 'document';
  bool _uploading  = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_titleCtrl.text.trim().isEmpty || _urlCtrl.text.trim().isEmpty) return;
    setState(() => _uploading = true);
    try {
      await ref.read(dioProvider).post(
        '/classes/${widget.classId}/materials/',
        data: {
          'title':         _titleCtrl.text.trim(),
          'material_type': _type,
          'url':           _urlCtrl.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      setState(() => _uploading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottom),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.all(Radius.circular(28)),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 40, height: 4,
          decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(2)),
        ),
        const SizedBox(height: 18),
        const Text('Add File',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        AppDropdown<String>(
          label: 'Type',
          sheetTitle: 'File Type',
          value: _type,
          items: const [
            AppDropdownItem(
              value: 'document',
              label: 'Document',
              subtitle: 'PDF, Word, or study guide',
              icon: Icons.description_rounded,
            ),
            AppDropdownItem(
              value: 'image',
              label: 'Image',
              subtitle: 'Diagram, chart, or photo',
              icon: Icons.image_rounded,
            ),
            AppDropdownItem(
              value: 'video',
              label: 'Video',
              subtitle: 'Lesson recording or clip',
              icon: Icons.videocam_rounded,
            ),
            AppDropdownItem(
              value: 'link',
              label: 'Link',
              subtitle: 'External website or resource',
              icon: Icons.link_rounded,
            ),
          ],
          onChanged: (v) => setState(() => _type = v),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _urlCtrl,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
              labelText: 'URL', hintText: 'https://'),
        ),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: _uploading ? null : _submit,
            child: _uploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('Add File'),
          ),
        ),
      ]),
    );
  }
}

// -- Attach button (used in older dialogs, kept for compat) --------------------

// ignore: unused_element
class _AttachBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
  const _AttachBtn(
      {required this.icon,
      required this.label,
      required this.color,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: color.withAlpha(18),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withAlpha(60)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  fontSize: 13,
                  color: color,
                  fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }
}

// -- Stat pill -----------------------------------------------------------------

// ignore: unused_element
class _StatPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _StatPill(
      {required this.icon, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(20),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: color, size: 14),
        const SizedBox(width: 5),
        Text(label,
            style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w500)),
      ]),
    );
  }
}

// -- Round icon ----------------------------------------------------------------

class RoundIcon extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const RoundIcon(
      {super.key,
      required this.icon,
      required this.color,
      this.size = 42});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(size / 3),
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

// -- Announcements tab ---------------------------------------------------------

class _AnnouncementsTab extends ConsumerStatefulWidget {
  final List announcements;
  final List materials;
  final String classId;
  final VoidCallback onRefresh;
  const _AnnouncementsTab({
    required this.announcements,
    required this.materials,
    required this.classId,
    required this.onRefresh,
  });

  @override
  ConsumerState<_AnnouncementsTab> createState() =>
      _AnnouncementsTabState();
}

class _AnnouncementsTabState extends ConsumerState<_AnnouncementsTab> {
  IconData _iconFor(String type) {
    switch (type) {
      case 'document': return Icons.picture_as_pdf_rounded;
      case 'video':    return Icons.play_circle_outline_rounded;
      case 'link':     return Icons.link_rounded;
      case 'image':    return Icons.image_outlined;
      default:         return Icons.attach_file_rounded;
    }
  }

  Color _colorFor(String type) {
    switch (type) {
      case 'document': return AppTheme.accentVocabulary;
      case 'video':    return AppTheme.accentConjugation;
      case 'link':     return AppTheme.accentSpelling;
      case 'image':    return AppTheme.accentGrammar;
      default:         return AppTheme.primaryDark;
    }
  }

  Future<void> _deleteMaterial(String materialId) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete File'),
        content: const Text('This will permanently remove the file.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel')),
          FilledButton(
            style:
                FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await ref
        .read(dioProvider)
        .delete('/classes/${widget.classId}/materials/$materialId/');
    widget.onRefresh();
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

  @override
  Widget build(BuildContext context) {
    final allItems = <Map<String, dynamic>>[];

    for (final a in widget.announcements) {
      allItems.add({
        'type': 'announcement',
        'data': a,
        'timestamp': a['created_at']?.toString() ?? '',
      });
    }
    for (final m in widget.materials) {
      allItems.add({
        'type': 'material',
        'data': m,
        'timestamp': m['created_at']?.toString() ?? '',
      });
    }
    allItems.sort((a, b) {
      final aT = a['timestamp'] as String;
      final bT = b['timestamp'] as String;
      return bT.compareTo(aT);
    });

    if (allItems.isEmpty) {
      return _EmptyState(
        icon: Icons.campaign_outlined,
        message: 'No posts or files yet',
        hint: 'Tap "Announce" or "File" to add content to your class',
      );
    }

    return RefreshIndicator(
      onRefresh: () async => widget.onRefresh(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        itemCount: allItems.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final item = allItems[i];
          if (item['type'] == 'announcement') {
            return _buildAnnouncementCard(
                item['data'] as Map<String, dynamic>);
          } else {
            return _buildMaterialCard(
                item['data'] as Map<String, dynamic>);
          }
        },
      ),
    );
  }

  Widget _buildAnnouncementCard(Map<String, dynamic> a) {
    return ContentAnnouncementCard(
      item: a,
      isTeacher: true,
      onEdit: () async {
        final isPublished = a['published'] == true;
        if (isPublished) {
          if (context.mounted) context.push('/announcements/${a['id']}');
        } else {
          final classesResp = await ref.read(dioProvider).get('/classes/');
          if (!context.mounted) return;
          await showAnnouncementSheet(
            context,
            classes: classesResp.data as List<dynamic>,
            existingAnnouncement: Map<String, dynamic>.from(a),
            onPosted: widget.onRefresh,
          );
        }
      },
      onDelete: () async {
        await ref.read(dioProvider).delete('/announcements/${a['id']}/');
        widget.onRefresh();
      },
    );
  }

  Widget _buildMaterialCard(Map<String, dynamic> m) {
    final type  = m['material_type']?.toString() ?? 'link';
    final title = m['title']?.toString()          ?? '';
    final date  = _formatDate(m['created_at']?.toString());
    final icon  = _iconFor(type);
    final color = _colorFor(type);

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.softShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 4,
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Row(children: [
                  Container(
                    width: 32, height: 32,
                    decoration: BoxDecoration(
                      color: color.withAlpha(20),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, color: color, size: 16),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 14,
                              color: AppTheme.primaryDark)),
                      if (date != null)
                        Text(date,
                            style: const TextStyle(
                                fontSize: 11, color: AppTheme.mutedForeground)),
                    ]),
                  ),
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_horiz_rounded,
                        size: 18, color: AppTheme.mutedForeground),
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                          value: 'delete',
                          child: Row(children: [
                            Icon(Icons.delete_outline, color: Colors.red, size: 18),
                            SizedBox(width: 8),
                            Text('Delete', style: TextStyle(color: Colors.red)),
                          ])),
                    ],
                    onSelected: (v) async {
                      if (v == 'delete') {
                        await _deleteMaterial(m['id'].toString());
                      }
                    },
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

// -- Lessons tab ---------------------------------------------------------------

class _LessonsTab extends ConsumerWidget {
  final List lessons;
  final String classId;
  final String className;
  final VoidCallback onRefresh;
  const _LessonsTab({
    required this.lessons,
    required this.classId,
    required this.className,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (lessons.isEmpty) {
      return _EmptyState(
        icon: Icons.menu_book_outlined,
        message: 'No lessons yet',
        hint: 'Tap the + button to publish a lesson',
      );
    }
    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        itemCount: lessons.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final l = Map<String, dynamic>.from(lessons[i] as Map);
          final lessonId = l['id']?.toString() ?? '';
          final item = {
            ...l,
            if ((l['audience_label'] as String? ?? '').isEmpty)
              'audience_label': className,
          };
          return ContentLessonCard(
            item: item,
            isTeacher: true,
            onView: () async {
              await context.push('/teacher/classes/$classId/lessons/$lessonId');
              onRefresh();
            },
            onEdit: () async {
              final encodedName = Uri.encodeComponent(className);
              await context.push(
                  '/teacher/classes/$classId/lessons/$lessonId/edit?className=$encodedName');
              onRefresh();
            },
            onDelete: () async {
              final ok = await _confirmDeleteDialog(context, 'lesson');
              if (ok != true) return;
              try {
                await ref
                    .read(dioProvider)
                    .delete('/classes/$classId/lessons/$lessonId/');
                onRefresh();
              } catch (_) {}
            },
          );
        },
      ),
    );
  }
}

// -- Quizzes Tab ---------------------------------------------------------------

class _QuizzesTab extends ConsumerWidget {
  final List quizzes;
  final String classId;
  final VoidCallback onRefresh;
  const _QuizzesTab({
    required this.quizzes,
    required this.classId,
    required this.onRefresh,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (quizzes.isEmpty) {
      return const _EmptyState(
        icon: Icons.quiz_outlined,
        message: 'No quizzes yet',
        hint: 'Tap the + button to create a quiz',
      );
    }
    return RefreshIndicator(
      onRefresh: () async => onRefresh(),
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
        itemCount: quizzes.length,
        separatorBuilder: (_, __) => const SizedBox(height: 14),
        itemBuilder: (_, i) {
          final q = Map<String, dynamic>.from(quizzes[i] as Map);
          final quizId = q['id']?.toString() ?? '';
          return ContentQuizCard(
            item: q,
            isTeacher: true,
            onTap: () => Navigator.of(context, rootNavigator: true).push(
              MaterialPageRoute(
                builder: (_) => QuizDetailScreen(quizId: quizId, isTeacher: true),
              ),
            ),
            onEdit: () async {
              await context.push('/teacher/quizzes/$quizId/edit');
              onRefresh();
            },
            onDelete: () async {
              final ok = await _confirmDeleteDialog(context, 'quiz');
              if (ok != true) return;
              try {
                await ref.read(dioProvider).delete('/quizzes/$quizId/');
                onRefresh();
              } catch (_) {}
            },
          );
        },
      ),
    );
  }
}

// -- Shared confirm dialog -----------------------------------------------------

Future<bool?> _confirmDeleteDialog(BuildContext context, String itemLabel) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: const Text('Confirm'),
      content: Text('Are you sure you want to delete this $itemLabel?'),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel')),
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red))),
      ],
    ),
  );
}


