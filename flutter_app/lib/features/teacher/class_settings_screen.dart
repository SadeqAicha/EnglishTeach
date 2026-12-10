import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

class ClassSettingsScreen extends ConsumerStatefulWidget {
  final String classId;
  const ClassSettingsScreen({super.key, required this.classId});

  @override
  ConsumerState<ClassSettingsScreen> createState() => _ClassSettingsScreenState();
}

class _ClassSettingsScreenState extends ConsumerState<ClassSettingsScreen> {
  final _nameCtrl = TextEditingController();
  Map<String, dynamic>? _cls;
  List _students = [];
  bool _loading = true;
  bool _saving = false;
  bool _showDanger = false;
  bool _deleting = false;
  bool _uploadingCover = false;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final dio = ref.read(dioProvider);
      final results = await Future.wait([
        dio.get('/classes/${widget.classId}/'),
        dio.get('/classes/${widget.classId}/students/'),
      ]);
      _cls = results[0].data;
      _students = results[1].data is List
          ? results[1].data
          : (results[1].data['results'] ?? []);
      _nameCtrl.text = _cls?['name'] ?? '';
    } catch (_) {
      // students endpoint may not exist — load only class
      try {
        final resp = await ref.read(dioProvider).get('/classes/${widget.classId}/');
        _cls = resp.data;
        _nameCtrl.text = _cls?['name'] ?? '';
      } catch (_) {}
    }
    setState(() => _loading = false);
  }

  Future<void> _saveName() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    setState(() { _saving = true; _saveError = null; });
    try {
      await ref.read(dioProvider).put(
        '/classes/${widget.classId}/',
        data: {'name': name},
      );
      setState(() => _cls = {...?_cls, 'name': name});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Class name updated.'), duration: Duration(seconds: 2)),
      );
    } on DioException catch (e) {
      setState(() => _saveError = e.response?.data?['name']?.first ?? 'Failed to save.');
    } finally {
      setState(() => _saving = false);
    }
  }

  Future<void> _uploadCover(Uint8List bytes, String filename) async {
    setState(() => _uploadingCover = true);
    try {
      final url = await uploadCoverImage(
        ref.read(dioProvider),
        endpoint: '/classes/${widget.classId}/cover/',
        bytes: bytes,
        filename: filename,
      );
      if (mounted) {
        setState(() => _cls = {...?_cls, 'cover_image': url});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cover image updated.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to upload cover image.')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _removeCover() async {
    setState(() => _uploadingCover = true);
    try {
      await deleteCoverImage(
        ref.read(dioProvider),
        endpoint: '/classes/${widget.classId}/cover/',
      );
      if (mounted) {
        setState(() => _cls = {...?_cls, 'cover_image': null});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cover image removed.')),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to remove cover image.')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _deleteClass() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Class', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text(
          'All students will be unenrolled and all quizzes permanently deleted. This cannot be undone.',
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: Colors.red),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Delete permanently'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel'),
              ),
            ]),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    setState(() => _deleting = true);
    try {
      await ref.read(dioProvider).delete('/classes/${widget.classId}/');
      if (mounted) context.go('/teacher/dashboard');
    } catch (_) {
      setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final code     = _cls?['class_code'] as String? ?? '';
    final students = _cls?['student_count'] as int? ?? _students.length;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(title: const Text('Class Settings')),
      body: _loading
          ? const LoadingCenter()
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [

                // ── Class Info ──────────────────────────────────────
                _SectionLabel('Class Info'),
                const SizedBox(height: 10),
                AppCard(
                  child: Column(children: [
                    // Class code row
                    Row(children: [
                      RoundIcon(icon: Icons.vpn_key_rounded, color: AppTheme.primaryDark, size: 44),
                      const SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Class Code', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        const SizedBox(height: 2),
                        Text(code,
                            style: const TextStyle(fontFamily: 'monospace', fontSize: 20,
                                fontWeight: FontWeight.bold, color: AppTheme.primaryDark, letterSpacing: 4)),
                      ])),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded, color: AppTheme.primaryDark),
                        tooltip: 'Copy code',
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: code));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Copied!'), duration: Duration(seconds: 2)),
                          );
                        },
                      ),
                    ]),
                    const Divider(height: 24),
                    // Students count
                    Row(children: [
                      RoundIcon(icon: Icons.people_outline_rounded, color: AppTheme.accentConjugation, size: 44),
                      const SizedBox(width: 14),
                      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Enrolled Students', style: TextStyle(color: Colors.grey, fontSize: 12)),
                        const SizedBox(height: 2),
                        Text('$students students',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
                      ]),
                    ]),
                  ]),
                ),

                const SizedBox(height: 24),

                // ── Cover Image ─────────────────────────────────────
                _SectionLabel('Class Cover'),
                const SizedBox(height: 10),
                CoverPickerCard(
                  imageUrl: _cls?['cover_image'] as String?,
                  fallbackGradient: CoverGradients.forClass(_cls?['name'] as String? ?? ''),
                  fallbackIcon: Icons.school_rounded,
                  uploading: _uploadingCover,
                  onPicked: _uploadCover,
                  onRemoved: _removeCover,
                ),

                const SizedBox(height: 24),

                // ── Edit Name ───────────────────────────────────────
                _SectionLabel('Class Name'),
                const SizedBox(height: 10),
                AppCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Class name',
                        prefixIcon: Icon(Icons.class_outlined, color: AppTheme.primaryDark),
                      ),
                    ),
                    if (_saveError != null) ...[
                      const SizedBox(height: 8),
                      Text(_saveError!, style: const TextStyle(color: Colors.red, fontSize: 13)),
                    ],
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _saving ? null : _saveName,
                      child: _saving
                          ? const SizedBox(width: 20, height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Text('Save Changes'),
                    ),
                  ]),
                ),

                // ── Students list ───────────────────────────────────
                if (_students.isNotEmpty) ...[
                  const SizedBox(height: 24),
                  _SectionLabel('Students (${_students.length})'),
                  const SizedBox(height: 10),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: _students.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, indent: 60),
                      itemBuilder: (_, i) {
                        final s = _students[i];
                        final name = s['display_name'] as String? ?? s['email'] as String? ?? '—';
                        return ListTile(
                          leading: CircleAvatar(
                            backgroundColor: AppTheme.primaryDark.withAlpha(20),
                            child: Text(name[0].toUpperCase(),
                                style: const TextStyle(color: AppTheme.primaryDark, fontWeight: FontWeight.bold)),
                          ),
                          title: Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(s['email'] as String? ?? '',
                              style: const TextStyle(fontSize: 12, color: Colors.grey)),
                        );
                      },
                    ),
                  ),
                ],

                const SizedBox(height: 32),

                // ── Delete (hidden by default) ───────────────────────
                GestureDetector(
                  onTap: () => setState(() => _showDanger = !_showDanger),
                  child: Row(children: [
                    _SectionLabel('Delete Class', color: Colors.red),
                    const Spacer(),
                    Icon(_showDanger ? Icons.expand_less : Icons.expand_more,
                        color: Colors.red, size: 20),
                  ]),
                ),

                if (_showDanger) ...[
                  const SizedBox(height: 10),
                  AppCard(
                    color: Colors.red.shade50,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Text(
                        'All students will be unenrolled and all quizzes permanently deleted. This cannot be undone.',
                        style: TextStyle(color: Colors.red, fontSize: 13, height: 1.5),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton(
                        onPressed: _deleting ? null : _deleteClass,
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.red.shade300),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: _deleting
                            ? const SizedBox(width: 16, height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red))
                            : const Text('Delete permanently', style: TextStyle(color: Colors.red)),
                      ),
                    ]),
                  ),
                ],

                const SizedBox(height: 40),
              ],
            ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  final Color color;
  const _SectionLabel(this.text, {this.color = Colors.grey});
  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold,
          color: color, letterSpacing: 0.5));
}
