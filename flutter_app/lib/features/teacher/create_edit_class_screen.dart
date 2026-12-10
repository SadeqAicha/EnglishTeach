import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/article_card.dart';

class CreateEditClassScreen extends ConsumerStatefulWidget {
  final String? classId;
  const CreateEditClassScreen({super.key, this.classId});

  @override
  ConsumerState<CreateEditClassScreen> createState() => _CreateEditClassScreenState();
}

class _CreateEditClassScreenState extends ConsumerState<CreateEditClassScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  bool _loading = false;
  bool _deleting = false;
  String? _error;
  String? _existingCoverUrl;
  Uint8List? _coverBytes;
  String? _coverFilename;
  bool _removeCover = false;
  bool get _isEdit => widget.classId != null;

  @override
  void initState() {
    super.initState();
    if (_isEdit) _loadClass();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadClass() async {
    final resp = await ref.read(dioProvider).get('/classes/${widget.classId}/');
    _nameCtrl.text = resp.data['name'];
    _existingCoverUrl = resp.data['cover_image'] as String?;
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() { _loading = true; _error = null; });
    try {
      final dio = ref.read(dioProvider);
      final String targetId;
      if (_isEdit) {
        await dio.put('/classes/${widget.classId}/', data: {'name': _nameCtrl.text.trim()});
        targetId = widget.classId!;
      } else {
        final resp = await dio.post('/classes/', data: {'name': _nameCtrl.text.trim()});
        targetId = resp.data['id'].toString();
      }
      if (_coverBytes != null && _coverFilename != null) {
        await uploadCoverImage(
          dio,
          endpoint: '/classes/$targetId/cover/',
          bytes: _coverBytes!,
          filename: _coverFilename!,
        );
      } else if (_isEdit && _removeCover) {
        await deleteCoverImage(dio, endpoint: '/classes/$targetId/cover/');
      }
      if (mounted) context.pop();
    } on DioException catch (e) {
      setState(() { _error = e.response?.data?['name']?.first ?? 'Failed to save class.'; });
    } finally {
      if (mounted) setState(() { _loading = false; });
    }
  }

  Future<void> _deleteClass() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete Class', style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text(
          'All students will be removed and all quizzes deleted. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete permanently'),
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
    return Scaffold(
      appBar: AppBar(title: Text(_isEdit ? 'Edit Class' : 'New Class')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
              const SizedBox(height: 12),
            ],
            CoverPickerCard(
              imageUrl: _removeCover ? null : _existingCoverUrl,
              localBytes: _coverBytes,
              fallbackGradient: CoverGradients.forClass(_nameCtrl.text),
              fallbackIcon: Icons.school_rounded,
              uploading: _loading,
              onPicked: (bytes, name) => setState(() {
                _coverBytes = bytes;
                _coverFilename = name;
                _removeCover = false;
              }),
              onRemoved: () => setState(() {
                _coverBytes = null;
                _coverFilename = null;
                _existingCoverUrl = null;
                _removeCover = true;
              }),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: 'Class Name',
                prefixIcon: Icon(Icons.class_outlined, color: AppTheme.primaryDark),
              ),
              validator: (v) => v == null || v.isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: _loading ? null : _save,
                child: _loading
                    ? const SizedBox(width: 22, height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : Text(_isEdit ? 'Save Changes' : 'Create Class'),
              ),
            ),
            // Delete button — only in edit mode
            if (_isEdit) ...[
              const SizedBox(height: 16),
              const Divider(),
              const SizedBox(height: 16),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _deleting ? null : _deleteClass,
                  icon: _deleting
                      ? const SizedBox(width: 18, height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red))
                      : const Icon(Icons.delete_outline_rounded, color: Colors.red),
                  label: const Text('Delete Class', style: TextStyle(color: Colors.red)),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Colors.red),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
