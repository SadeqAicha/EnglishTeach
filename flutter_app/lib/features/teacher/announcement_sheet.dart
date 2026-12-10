import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/lesson_media.dart';

// ── Priority ──────────────────────────────────────────────────────────────────

enum AnnouncePriority { info, important, urgent }

extension AnnouncePriorityExt on AnnouncePriority {
  String get label {
    switch (this) {
      case AnnouncePriority.info:      return 'Info';
      case AnnouncePriority.important: return 'Important';
      case AnnouncePriority.urgent:    return 'Urgent';
    }
  }

  IconData get icon {
    switch (this) {
      case AnnouncePriority.info:      return Icons.info_outline_rounded;
      case AnnouncePriority.important: return Icons.warning_amber_rounded;
      case AnnouncePriority.urgent:    return Icons.local_fire_department_rounded;
    }
  }

  Color get color {
    switch (this) {
      case AnnouncePriority.info:      return AppTheme.primaryDark;
      case AnnouncePriority.important: return AppTheme.accentSpelling;
      case AnnouncePriority.urgent:    return AppTheme.accentVocabulary;
    }
  }

  Color get softColor {
    switch (this) {
      case AnnouncePriority.info:      return AppTheme.surfaceAltAccent;
      case AnnouncePriority.important: return AppTheme.warningBg;
      case AnnouncePriority.urgent:    return AppTheme.destructiveSoft;
    }
  }

  /// Maps priority to a backend-readable string value.
  String get apiValue {
    switch (this) {
      case AnnouncePriority.info:      return 'info';
      case AnnouncePriority.important: return 'important';
      case AnnouncePriority.urgent:    return 'urgent';
    }
  }
}

// ── Class model ───────────────────────────────────────────────────────────────

class _ClassItem {
  final String id;
  final String label;
  final int students;
  _ClassItem({required this.id, required this.label, required this.students});
}

// ── Sheet entry point ─────────────────────────────────────────────────────────

/// Shows the full-screen announcement editor sheet.
///
/// [classes]            — teacher's class list (each item must have 'id', 'name').
/// [preSelectedIds]     — pre-tick specific class ids (ignored when [audienceAll]).
/// [existingAnnouncement] — pass an existing announcement map to enter edit mode.
/// [onPosted]           — called after a successful post/edit/schedule.
Future<void> showAnnouncementSheet(
  BuildContext context, {
  required List<dynamic> classes,
  List<String> preSelectedIds = const [],
  Map<String, dynamic>? existingAnnouncement,
  VoidCallback? onPosted,
}) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (_) => _AnnouncementSheet(
      classes: classes,
      preSelectedIds: preSelectedIds,
      existingAnnouncement: existingAnnouncement,
      onPosted: onPosted,
    ),
  );
}

// ── Main sheet widget ─────────────────────────────────────────────────────────

class _AnnouncementSheet extends ConsumerStatefulWidget {
  final List<dynamic> classes;
  final List<String> preSelectedIds;
  final Map<String, dynamic>? existingAnnouncement;
  final VoidCallback? onPosted;

  const _AnnouncementSheet({
    required this.classes,
    required this.preSelectedIds,
    this.existingAnnouncement,
    required this.onPosted,
  });

  @override
  ConsumerState<_AnnouncementSheet> createState() => _AnnouncementSheetState();
}

class _AnnouncementSheetState extends ConsumerState<_AnnouncementSheet> {
  // ── form fields ────────────────────────────────────────────────────────────
  final _titleCtrl   = TextEditingController();
  final _messageCtrl = TextEditingController();

  bool get _isEditMode => widget.existingAnnouncement != null;
  String? get _existingId => widget.existingAnnouncement?['id']?.toString();

  // ── audience ───────────────────────────────────────────────────────────────
  /// true  → send to ALL classes (default, like lesson editor)
  /// false → send to _selectedIds only
  bool _audienceAll = true;
  final Set<String> _selectedIds = {};

  // ── other options ──────────────────────────────────────────────────────────
  AnnouncePriority _priority    = AnnouncePriority.info;
  bool _pinned      = false;
  bool _comments    = true;
  bool _notify      = true;
  bool _scheduleNow = true;
  bool _showOptions = false;
  bool _showWhen    = false;
  DateTime? _scheduledAt;
  Map<String, dynamic>? _existingAttachment;
  Uint8List? _pendingFileBytes;
  String? _pendingFileName;
  String? _pendingFileType;
  bool _removeExistingAttachment = false;

  bool get _hasAttachment =>
      _pendingFileBytes != null ||
      (_existingAttachment != null && !_removeExistingAttachment);

  // ── poll state ─────────────────────────────────────────────────────────────
  bool _hasPoll = false;
  bool _pollAllowMultiple = false;
  final _pollQuestionCtrl = TextEditingController();
  final List<TextEditingController> _pollOptionCtrls = [];

  // ── submit state ───────────────────────────────────────────────────────────
  bool _posting = false;
  bool _hasChanges = false;
  String? _error;

  static const int _maxChars = 600;

  late List<_ClassItem> _classes;

  @override
  void initState() {
    super.initState();

    _classes = widget.classes.map((c) {
      final raw = c['students_count'] ?? c['student_count'] ?? c['students'] ?? 0;
      return _ClassItem(
        id:       c['id'].toString(),
        label:    (c['name'] ?? '').toString(),
        students: raw is int ? raw : (int.tryParse(raw.toString()) ?? 0),
      );
    }).toList();

    // Pre-select specific ids if provided, but keep audienceAll=true by default.
    if (widget.preSelectedIds.isNotEmpty) {
      _audienceAll = false;
      _selectedIds.addAll(widget.preSelectedIds);
    }

    // ── Edit mode: pre-fill fields from existing announcement ──────────────
    final existing = widget.existingAnnouncement;
    if (existing != null) {
      _titleCtrl.text   = existing['title'] as String? ?? '';
      _messageCtrl.text = existing['body']  as String? ?? '';

      final priorityStr = existing['priority'] as String? ?? 'info';
      _priority = AnnouncePriority.values.firstWhere(
        (p) => p.apiValue == priorityStr,
        orElse: () => AnnouncePriority.info,
      );
      _pinned   = existing['pinned']        as bool? ?? false;
      _comments = existing['allow_replies'] as bool? ?? true;
      _notify   = existing['notify']        as bool? ?? true;

      // Audience
      final audienceAll = existing['audience_all'] as bool? ?? true;
      if (!audienceAll) {
        _audienceAll = false;
        final ids = (existing['audience'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList();
        _selectedIds.addAll(ids);
      }

      if (existing['attachment'] is Map) {
        _existingAttachment = Map<String, dynamic>.from(existing['attachment'] as Map);
      }

      if (existing['poll'] is Map) {
        final poll = Map<String, dynamic>.from(existing['poll'] as Map);
        _hasPoll = true;
        _pollAllowMultiple = poll['allow_multiple'] as bool? ?? false;
        _pollQuestionCtrl.text = poll['question'] as String? ?? '';
        final opts = (poll['options'] as List<dynamic>? ?? []);
        for (final o in opts) {
          final text = o is Map ? (o['text'] as String? ?? '') : o.toString();
          _pollOptionCtrls.add(TextEditingController(text: text));
        }
      }
    }

    if (_pollOptionCtrls.length < 2) {
      while (_pollOptionCtrls.length < 2) {
        _pollOptionCtrls.add(TextEditingController());
      }
    }

    _titleCtrl.addListener(() => setState(() => _hasChanges = true));
    _messageCtrl.addListener(() => setState(() => _hasChanges = true));
    _pollQuestionCtrl.addListener(() => setState(() => _hasChanges = true));
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _messageCtrl.dispose();
    _pollQuestionCtrl.dispose();
    for (final c in _pollOptionCtrls) {
      c.dispose();
    }
    super.dispose();
  }

  // ── computed ───────────────────────────────────────────────────────────────

  List<_ClassItem> get _targetClasses =>
      _audienceAll ? _classes : _classes.where((c) => _selectedIds.contains(c.id)).toList();

  int get _reach => _targetClasses.fold(0, (s, c) => s + c.students);

  String get _audienceLabel {
    if (_audienceAll) return 'All classes';
    if (_selectedIds.isEmpty) return 'No class';
    if (_selectedIds.length == 1) {
      return _classes
          .firstWhere((c) => c.id == _selectedIds.first,
              orElse: () => _ClassItem(id: '', label: '', students: 0))
          .label;
    }
    return '${_selectedIds.length} classes';
  }

  bool get _canPost =>
      _titleCtrl.text.trim().isNotEmpty &&
      _messageCtrl.text.trim().isNotEmpty &&
      (_audienceAll || _selectedIds.isNotEmpty);

  void _toggleAudience(String id) => setState(() {
        if (_selectedIds.contains(id)) {
          _selectedIds.remove(id);
        } else {
          _selectedIds.add(id);
        }
      });

  // ── date picker ────────────────────────────────────────────────────────────

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt ?? now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt ?? now),
    );
    if (time == null || !mounted) return;
    setState(() {
      _scheduledAt =
          DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  // ── pick single attachment ─────────────────────────────────────────────────

  Future<void> _addAttachment(String type) async {
    final isImage = type == 'image';
    final picked = await FilePicker.platform.pickFiles(
      type: isImage ? FileType.image : FileType.custom,
      allowedExtensions: isImage ? null : kAllowedDocExtensions,
      withData: true,
    );
    if (picked == null || picked.files.isEmpty) return;
    final file = picked.files.first;
    final bytes = file.bytes;
    if (bytes == null) return;
    if (bytes.length > kMaxAttachmentBytes) {
      setState(() => _error = 'Attachment exceeds the 15 MB limit.');
      return;
    }
    setState(() {
      _error = null;
      _pendingFileBytes = bytes;
      _pendingFileName = file.name;
      _pendingFileType = isImage ? 'image' : 'document';
      _removeExistingAttachment = false;
    });
  }

  // ── close with draft prompt ────────────────────────────────────────────────

  Future<void> _onClose() async {
    final hasContent = _titleCtrl.text.trim().isNotEmpty ||
        _messageCtrl.text.trim().isNotEmpty ||
        _pendingFileBytes != null;
    if (!_hasChanges || !hasContent) {
      if (mounted) Navigator.pop(context);
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Save as draft?'),
        content: const Text('You have unsaved changes. Save this announcement as a draft before closing?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('keep'),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('discard'),
            child: const Text('Discard', style: TextStyle(color: AppTheme.destructive)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.accentAnnounce),
            onPressed: () => Navigator.of(ctx).pop('draft'),
            child: const Text('Save draft'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') {
      Navigator.pop(context);
    } else if (choice == 'draft') {
      await _post(publish: false);
    }
  }

  // ── post ───────────────────────────────────────────────────────────────────

  Future<void> _post({bool publish = true}) async {
    if (publish && !_canPost) return;

    if (publish) {
      if (_titleCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Please add a title.');
        return;
      }
      if (_messageCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Please write a message.');
        return;
      }
    }
    // Validate: audience
    if (!_audienceAll && _selectedIds.isEmpty) {
      setState(() => _error = 'Select at least one class.');
      return;
    }
    // Validate: schedule date if needed
    if (publish && !_scheduleNow && _scheduledAt == null) {
      setState(() => _error = 'Pick a date and time to schedule.');
      return;
    }
    if (publish &&
        !_scheduleNow &&
        _scheduledAt != null &&
        _scheduledAt!.isBefore(DateTime.now())) {
      setState(() => _error = 'Scheduled time must be in the future.');
      return;
    }

    final pollOptions = _pollOptionCtrls
        .map((c) => c.text.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    if (_hasPoll) {
      if (_pollQuestionCtrl.text.trim().isEmpty) {
        setState(() => _error = 'Enter a poll question or remove the poll.');
        return;
      }
      if (pollOptions.length < 2) {
        setState(() => _error = 'Add at least 2 poll options.');
        return;
      }
    }

    setState(() { _posting = true; _error = null; });

    try {
      final dio = ref.read(dioProvider);

      final bodyText = _messageCtrl.text.trim().isNotEmpty
          ? _messageCtrl.text.trim()
          : _titleCtrl.text.trim();

      final body = {
        'title':         _titleCtrl.text.trim(),
        'body':          bodyText,
        'published':     publish,
        'priority':      _priority.apiValue,
        'pinned':        _pinned,
        'allow_replies': _comments,
        'notify':        publish ? _notify : false,
        if (publish && !_scheduleNow && _scheduledAt != null)
          'scheduled_at': _scheduledAt!.toUtc().toIso8601String(),
        if (_hasPoll)
          'poll': {
            'question': _pollQuestionCtrl.text.trim(),
            'allow_multiple': _pollAllowMultiple,
            'options': pollOptions,
          }
        else if (_isEditMode)
          'poll': null,
      };

      // Determine target class ids
      final targets = _audienceAll
          ? _classes.map((c) => c.id).toList()
          : _selectedIds.toList();

      if (targets.isEmpty && !_audienceAll) {
        setState(() { _posting = false; _error = 'No classes found.'; });
        return;
      }

      // Single POST — backend creates one announcement with M2M audience
      String savedId = _existingId ?? '';
      if (_isEditMode) {
        // ── PATCH existing announcement ───────────────────────────────────
        await dio.patch('/announcements/$_existingId/', data: {
          ...body,
          'audience_all': _audienceAll,
          'audience':     targets,
        });
      } else {
        // ── POST new announcement ─────────────────────────────────────────
        final resp = await dio.post('/announcements/', data: {
          ...body,
          'audience_all': _audienceAll,
          'audience':     targets,
        });
        savedId = resp.data['id']?.toString() ?? '';
      }

      // Handle single attachment at the end of the announcement
      if (savedId.isNotEmpty) {
        if (_pendingFileBytes != null && _pendingFileName != null) {
          await uploadAttachment(
            dio,
            endpoint: '/announcements/$savedId/attachment/',
            bytes: _pendingFileBytes!,
            filename: _pendingFileName!,
          );
        } else if (_isEditMode && _removeExistingAttachment) {
          await deleteAttachment(
            dio,
            endpoint: '/announcements/$savedId/attachment/',
          );
        }
      }

      if (!mounted) return;
      Navigator.pop(context);
      widget.onPosted?.call();

      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Row(children: [
          const Icon(Icons.check_circle_rounded, color: Colors.white, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _isEditMode
                  ? 'Announcement updated'
                  : _scheduleNow
                      ? 'Announcement posted to ${targets.length} class${targets.length != 1 ? 'es' : ''}'
                      : 'Announcement scheduled for ${_formatDateTime(_scheduledAt!)}',
            ),
          ),
        ]),
        backgroundColor: AppTheme.accentAnnounce,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ));
    } on DioException catch (e) {
      final detail = e.response?.data?['detail'] ??
          e.response?.data?['body'] ??
          e.response?.data?.toString();
      setState(() {
        _posting = false;
        _error   = detail is String ? detail : 'Failed to post. Try again.';
      });
    } catch (_) {
      setState(() { _posting = false; _error = 'Failed to post. Try again.'; });
    }
  }

  // ── pickers ────────────────────────────────────────────────────────────────

  void _showPriorityPicker() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Priority',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            const SizedBox(height: 10),
            for (final p in AnnouncePriority.values)
              ListTile(
                leading: Icon(p.icon, color: p.color),
                title: Text(p.label,
                    style: const TextStyle(fontWeight: FontWeight.w600)),
                trailing: _priority == p
                    ? Icon(Icons.check_rounded, color: p.color)
                    : null,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                onTap: () {
                  setState(() => _priority = p);
                  Navigator.pop(context);
                },
              ),
          ]),
        ),
      ),
    );
  }

  void _showAudiencePicker() {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      isScrollControlled: true,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setS) {
          void toggle(String id) {
            setState(() => _toggleAudience(id));
            setS(() {});
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('Send to',
                    style: TextStyle(
                        fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 14),

                // "All classes" row
                _AudienceRow(
                  label: 'All classes',
                  subtitle: '${_classes.fold(0, (s, c) => s + c.students)} students',
                  checked: _audienceAll,
                  onTap: () {
                    setState(() { _audienceAll = true; _selectedIds.clear(); });
                    setS(() {});
                  },
                ),
                const SizedBox(height: 6),
                const Divider(),
                const SizedBox(height: 6),

                // Individual classes
                for (final c in _classes)
                  _AudienceRow(
                    label: c.label,
                    subtitle: '${c.students} students',
                    checked: !_audienceAll && _selectedIds.contains(c.id),
                    onTap: () {
                      setState(() => _audienceAll = false);
                      setS(() {});
                      toggle(c.id);
                    },
                  ),

                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Done'),
                  ),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  // ── build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final mq        = MediaQuery.of(context);
    final topPad    = mq.padding.top;
    final bottomPad = mq.viewInsets.bottom + mq.padding.bottom;
    final maxHeight = mq.size.height - topPad - 24; // never go under notch

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onClose();
      },
      child: Padding(
      padding: EdgeInsets.only(top: topPad),
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: const BoxDecoration(
          color: AppTheme.muted,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        child: Column(children: [
        // Drag handle
        const SizedBox(height: 10),
        Container(
          width: 36, height: 4,
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(120),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              _buildGradientCard(),
              if (_hasPoll) ...[
                const SizedBox(height: 16),
                _buildSection('Poll', _buildPollCard()),
              ],
              const SizedBox(height: 16),
              _buildCollapsibleSection(
                'Options',
                expanded: _showOptions,
                onToggle: () => setState(() => _showOptions = !_showOptions),
                child: _buildOptions(),
              ),
              const SizedBox(height: 12),
              _buildCollapsibleSection(
                'When?',
                expanded: _showWhen,
                onToggle: () => setState(() => _showWhen = !_showWhen),
                child: _buildSchedule(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                _buildErrorBanner(),
              ],
            ],
          ),
        ),
        _buildPostButton(bottomPad),
      ]),
      ),
      ),
    );
  }

  // ─ Gradient card ───────────────────────────────────────────────────────────

  Widget _buildGradientCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [

        // ── top row: chips + X ─────────────────────────────────────────────
        Row(children: [
          Expanded(
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              // Priority chip
              GestureDetector(
                onTap: _showPriorityPicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(_priority.icon, size: 12, color: _priority.color),
                    const SizedBox(width: 4),
                    Text(_priority.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: _priority.color,
                        )),
                  ]),
                ),
              ),

              // Audience chip
              GestureDetector(
                onTap: _showAudiencePicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _audienceAll
                        ? AppTheme.accentDialogue.withAlpha(60)
                        : Colors.white.withAlpha(50),
                    borderRadius: BorderRadius.circular(20),
                    border: _audienceAll
                        ? Border.all(
                            color: AppTheme.accentDialogue.withAlpha(120))
                        : null,
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                      _audienceAll
                          ? Icons.groups_rounded
                          : Icons.group_outlined,
                      size: 12,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 4),
                    Text(_audienceLabel,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        )),
                    const SizedBox(width: 4),
                    const Icon(Icons.expand_more_rounded,
                        size: 13, color: Colors.white70),
                  ]),
                ),
              ),
            ]),
          ),

          // Close (X) button
          GestureDetector(
            onTap: _onClose,
            child: Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(40),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.close_rounded,
                  size: 18, color: Colors.white),
            ),
          ),
        ]),

        // ── title ──────────────────────────────────────────────────────────
        const SizedBox(height: 18),
        TextField(
          controller: _titleCtrl,
          textCapitalization: TextCapitalization.sentences,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w900,
            height: 1.2,
            letterSpacing: -0.3,
          ),
          decoration: const InputDecoration(
            hintText: 'Announcement title',
            hintStyle: TextStyle(
              color: Colors.white54,
              fontSize: 26,
              fontWeight: FontWeight.w900,
            ),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: EdgeInsets.zero,
            isDense: true,
          ),
          maxLines: null,
          minLines: 1,
        ),

        // ── message ────────────────────────────────────────────────────────
        const SizedBox(height: 10),
        TextField(
          controller: _messageCtrl,
          maxLines: null,
          minLines: 3,
          maxLength: _maxChars,
          textCapitalization: TextCapitalization.sentences,
          style: TextStyle(
            color: Colors.white.withAlpha(230),
            fontSize: 15,
            height: 1.6,
          ),
          decoration: InputDecoration(
            hintText: 'Hello class! Don\'t forget…',
            hintStyle: const TextStyle(color: Colors.white38, fontSize: 15),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
            contentPadding: EdgeInsets.zero,
            isDense: true,
            counterStyle:
                const TextStyle(color: Colors.white38, fontSize: 11),
            counterText: '${_messageCtrl.text.length}/$_maxChars',
          ),
        ),

        // ── single attachment preview (at the end) ─────────────────────────
        if (_hasAttachment) ...[
          const SizedBox(height: 12),
          AttachmentPreviewCard(
            attachment: _removeExistingAttachment ? null : _existingAttachment,
            localBytes: _pendingFileBytes,
            localName: _pendingFileName,
            localType: _pendingFileType,
            darkBackground: true,
            onRemove: () => setState(() {
              _pendingFileBytes = null;
              _pendingFileName = null;
              _pendingFileType = null;
              if (_existingAttachment != null) {
                _removeExistingAttachment = true;
              }
            }),
          ),
        ],

        // ── attach & poll buttons ──────────────────────────────────────────
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          GestureDetector(
            onTap: () => showModalBottomSheet(
              context: context,
              shape: const RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(20))),
              builder: (_) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: Icon(Icons.image_outlined,
                        color: AppTheme.accentGrammar),
                    title: const Text('Image'),
                    subtitle: const Text('JPG, PNG, WEBP, GIF (max 15 MB)'),
                    onTap: () {
                      Navigator.pop(context);
                      _addAttachment('image');
                    },
                  ),
                  ListTile(
                    leading: Icon(Icons.picture_as_pdf_rounded,
                        color: AppTheme.accentVocabulary),
                    title: const Text('Document'),
                    subtitle: const Text('PDF, PowerPoint, Word, Excel (max 15 MB)'),
                    onTap: () {
                      Navigator.pop(context);
                      _addAttachment('document');
                    },
                  ),
                ]),
              ),
            ),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(30),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white30),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.attach_file_rounded, size: 13, color: Colors.white),
                const SizedBox(width: 5),
                Text(_hasAttachment ? 'Replace file' : 'Attach',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Colors.white)),
              ]),
            ),
          ),
          GestureDetector(
            onTap: () => setState(() {
              _hasPoll = !_hasPoll;
              _hasChanges = true;
            }),
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: _hasPoll ? Colors.white : Colors.white.withAlpha(30),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: _hasPoll ? Colors.white : Colors.white30,
                ),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  Icons.poll_rounded,
                  size: 13,
                  color: _hasPoll ? AppTheme.primaryDark : Colors.white,
                ),
                const SizedBox(width: 5),
                Text(
                  _hasPoll ? 'Poll added' : 'Add poll',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: _hasPoll ? AppTheme.primaryDark : Colors.white,
                  ),
                ),
              ]),
            ),
          ),
        ]),

        // ── reach label ────────────────────────────────────────────────────
        if (_reach > 0) ...[
          const SizedBox(height: 10),
          Text(
            '$_reach student${_reach != 1 ? 's' : ''} will get this',
            style: const TextStyle(
                fontSize: 11, color: Colors.white60),
          ),
        ],
      ]),
    );
  }

  // ─ Poll Builder ───────────────────────────────────────────────────────────

  Widget _buildPollCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: AppTheme.cardShadow, blurRadius: 8)],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.poll_rounded,
                size: 18, color: AppTheme.accentAnnounce),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Poll question & options',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() {
                _hasPoll = false;
                _hasChanges = true;
              }),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.destructive,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Remove', style: TextStyle(fontSize: 12)),
            ),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: _pollQuestionCtrl,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              hintText: 'Ask a question...',
              filled: true,
              fillColor: AppTheme.background,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppTheme.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppTheme.border),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ..._pollOptionCtrls.asMap().entries.map((entry) {
            final idx = entry.key;
            final ctrl = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => _hasChanges = true,
                    decoration: InputDecoration(
                      hintText: 'Option ${idx + 1}',
                      filled: true,
                      fillColor: AppTheme.background,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 11),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppTheme.border),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppTheme.border),
                      ),
                    ),
                  ),
                ),
                if (_pollOptionCtrls.length > 2)
                  IconButton(
                    icon: const Icon(Icons.close_rounded,
                        size: 18, color: AppTheme.mutedForeground),
                    onPressed: () => setState(() {
                      ctrl.dispose();
                      _pollOptionCtrls.removeAt(idx);
                      _hasChanges = true;
                    }),
                  ),
              ]),
            );
          }),
          if (_pollOptionCtrls.length < 6)
            TextButton.icon(
              onPressed: () => setState(() {
                _pollOptionCtrls.add(TextEditingController());
                _hasChanges = true;
              }),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Add option'),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              ),
            ),
          const Divider(height: 16),
          _OptionRow(
            icon: Icons.checklist_rounded,
            label: 'Allow multiple choices',
            value: _pollAllowMultiple,
            onChanged: (v) => setState(() {
              _pollAllowMultiple = v;
              _hasChanges = true;
            }),
          ),
        ],
      ),
    );
  }

  // ─ Options ────────────────────────────────────────────────────────────────

  Widget _buildOptions() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [BoxShadow(color: AppTheme.cardShadow, blurRadius: 8)],
      ),
      child: Column(children: [
        _OptionRow(
          icon: Icons.push_pin_rounded,
          label: 'Pin to top',
          value: _pinned,
          onChanged: (v) => setState(() => _pinned = v),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        _OptionRow(
          icon: Icons.chat_bubble_outline_rounded,
          label: 'Allow replies',
          value: _comments,
          onChanged: (v) => setState(() => _comments = v),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        _OptionRow(
          icon: Icons.notifications_outlined,
          label: 'Push notification',
          value: _notify,
          onChanged: (v) => setState(() => _notify = v),
        ),
      ]),
    );
  }

  // ─ Schedule ───────────────────────────────────────────────────────────────

  Widget _buildSchedule() {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: _ScheduleButton(
            label: 'Now',
            selected: _scheduleNow,
            onTap: () => setState(() => _scheduleNow = true),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _ScheduleButton(
            label: 'Schedule',
            selected: !_scheduleNow,
            onTap: () => setState(() => _scheduleNow = false),
          ),
        ),
      ]),
      if (!_scheduleNow) ...[
        const SizedBox(height: 10),
        GestureDetector(
          onTap: _pickDate,
          child: Container(
            padding: const EdgeInsets.symmetric(
                horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(color: AppTheme.cardShadow, blurRadius: 8)
              ],
            ),
            child: Row(children: [
              Icon(Icons.calendar_month_rounded,
                  color: AppTheme.primaryDark, size: 20),
              const SizedBox(width: 10),
              Text(
                _scheduledAt != null
                    ? _formatDateTime(_scheduledAt!)
                    : 'Pick a date & time',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: _scheduledAt != null
                      ? AppTheme.primaryDark
                      : Colors.grey,
                ),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }

  // ─ Error banner ───────────────────────────────────────────────────────────

  Widget _buildErrorBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        border: Border.all(color: Colors.red.shade200),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded, color: Colors.red, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(_error!,
              style: const TextStyle(color: Colors.red, fontSize: 13)),
        ),
        GestureDetector(
          onTap: () => setState(() => _error = null),
          child: const Icon(Icons.close_rounded, color: Colors.red, size: 16),
        ),
      ]),
    );
  }

  // ─ Post button ────────────────────────────────────────────────────────────

  Widget _buildPostButton(double bottomPad) {
    return Container(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + bottomPad),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
              color: AppTheme.cardShadow,
              blurRadius: 12,
              offset: const Offset(0, -4)),
        ],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: double.infinity,
          height: 54,
          child: FilledButton.icon(
            onPressed: (_canPost && !_posting) ? _post : null,
            style: FilledButton.styleFrom(
              backgroundColor:
                  _canPost ? AppTheme.accentAnnounce : Colors.grey.shade300,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
            icon: _posting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2.5, color: Colors.white))
                : const Icon(Icons.send_rounded),
            label: Text(
              _posting
                  ? (_isEditMode ? 'Saving…' : 'Posting…')
                  : _isEditMode
                      ? 'Save changes'
                      : _scheduleNow
                          ? 'Post announcement'
                          : 'Schedule announcement',
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
        ),
        if (!_canPost) ...[
          const SizedBox(height: 6),
          const Text(
            'Add a title and a message',
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ]),
    );
  }

  // ─ Helpers ────────────────────────────────────────────────────────────────

  Widget _buildCollapsibleSection(
    String label, {
    required bool expanded,
    required VoidCallback onToggle,
    required Widget child,
  }) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(children: [
            Text(label,
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w900)),
            const Spacer(),
            Icon(
              expanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: AppTheme.mutedForeground,
            ),
          ]),
        ),
      ),
      if (expanded) ...[
        const SizedBox(height: 6),
        child,
      ],
    ]);
  }

  Widget _buildSection(String label, Widget child) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 4, bottom: 10),
        child: Text(label,
            style: const TextStyle(
                fontSize: 13, fontWeight: FontWeight.w900)),
      ),
      child,
    ]);
  }

  static String _formatDateTime(DateTime dt) {
    final months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year}  $h:$m';
  }
}

// ── Audience picker row ───────────────────────────────────────────────────────

class _AudienceRow extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool checked;
  final VoidCallback onTap;
  const _AudienceRow({
    required this.label,
    required this.subtitle,
    required this.checked,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(bottom: 8),
        padding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: checked ? AppTheme.primaryDark : Colors.transparent,
            width: 2,
          ),
          boxShadow: [BoxShadow(color: AppTheme.cardShadow, blurRadius: 6)],
        ),
        child: Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: checked ? AppTheme.primaryDark : Colors.transparent,
              border: Border.all(
                color: checked
                    ? AppTheme.primaryDark
                    : Colors.grey.shade400,
                width: 2,
              ),
              borderRadius: BorderRadius.circular(7),
            ),
            child: checked
                ? const Icon(Icons.check_rounded,
                    size: 14, color: Colors.white)
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
              Text(label,
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(subtitle,
                  style: const TextStyle(
                      fontSize: 11, color: Colors.grey)),
            ]),
          ),
        ]),
      ),
    );
  }
}

// ── Option row ────────────────────────────────────────────────────────────────

class _OptionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  const _OptionRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: AppTheme.surfaceAltAccent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: AppTheme.primaryDark),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(label,
              style: const TextStyle(
                  fontSize: 14, fontWeight: FontWeight.bold)),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeColor: AppTheme.primaryDark,
        ),
      ]),
    );
  }
}

// ── Schedule button ───────────────────────────────────────────────────────────

class _ScheduleButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _ScheduleButton(
      {required this.label,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: selected ? AppTheme.surfaceAltAccent : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color:
                selected ? AppTheme.primaryDark : Colors.transparent,
            width: 2,
          ),
          boxShadow: selected
              ? []
              : [BoxShadow(color: AppTheme.cardShadow, blurRadius: 8)],
        ),
        child: Center(
          child: Text(label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color:
                    selected ? AppTheme.primaryDark : Colors.grey,
              )),
        ),
      ),
    );
  }
}


