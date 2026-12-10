import 'dart:convert';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:dio/dio.dart';
import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/ai_generation_overlay.dart';
import '../../core/widgets/article_card.dart';
import '../../core/widgets/lesson_media.dart';

// -----------------------------------------------------------------------------
// Block type catalogue
// -----------------------------------------------------------------------------

class _BT {
  final String label, description;
  final IconData icon;
  final Color color;
  final List<Map<String, dynamic>> ops;
  const _BT({required this.label, required this.description,
      required this.icon, required this.color, required this.ops});
}

final _kBlocks = [
  _BT(
    label: 'Section', description: 'A new part of the lesson',
    icon: Icons.title_rounded, color: AppTheme.accentGrammar,
    ops: [
      {'insert': '\n'},
      {'insert': 'New section'},
      {'insert': '\n', 'attributes': {'header': 2}},
    ],
  ),
  _BT(
    label: 'Vocabulary', description: 'Word list with definitions',
    icon: Icons.menu_book_outlined, color: AppTheme.accentVocabulary,
    ops: [
      {'insert': 'Vocabulary'},
      {'insert': '\n', 'attributes': {'header': 3}},
      {'insert': 'word', 'attributes': {'bold': true}},
      {'insert': ' — definition / translation'},
      {'insert': '\n', 'attributes': {'list': 'bullet'}},
      {'insert': 'word', 'attributes': {'bold': true}},
      {'insert': ' — definition / translation'},
      {'insert': '\n', 'attributes': {'list': 'bullet'}},
    ],
  ),
  _BT(
    label: 'Grammar rule', description: 'Highlighted box to remember',
    icon: Icons.lightbulb_outline_rounded, color: AppTheme.accentSpelling,
    ops: [
      {'insert': 'Rule: …', 'attributes': {'bold': true}},
      {'insert': '\n', 'attributes': {'blockquote': true}},
    ],
  ),
  _BT(
    label: 'Fill the gaps', description: 'Numbered gap-fill exercise',
    icon: Icons.edit_outlined, color: AppTheme.accentConjugation,
    ops: [
      {'insert': 'Exercise'},
      {'insert': '\n', 'attributes': {'header': 3}},
      {'insert': 'I ______ (go) …'},
      {'insert': '\n', 'attributes': {'list': 'ordered'}},
      {'insert': 'They ______ (be) …'},
      {'insert': '\n', 'attributes': {'list': 'ordered'}},
    ],
  ),
  _BT(
    label: 'Dialogue', description: 'A / B conversation',
    icon: Icons.chat_bubble_outline_rounded, color: AppTheme.accentDialogue,
    ops: [
      {'insert': 'Dialogue'},
      {'insert': '\n', 'attributes': {'header': 3}},
      {'insert': 'A:', 'attributes': {'bold': true}},
      {'insert': ' Hi! How are you?'},
      {'insert': '\n'},
      {'insert': 'B:', 'attributes': {'bold': true}},
      {'insert': ' …'},
      {'insert': '\n'},
    ],
  ),
  _BT(
    label: 'Reading', description: 'Text + comprehension questions',
    icon: Icons.article_outlined, color: AppTheme.accentReading,
    ops: [
      {'insert': 'Reading'},
      {'insert': '\n', 'attributes': {'header': 3}},
      {'insert': 'Read the text and answer the questions.'},
      {'insert': '\n'},
    ],
  ),
];

// -----------------------------------------------------------------------------
// Default content
// -----------------------------------------------------------------------------

Document _buildDefaultDoc() {
  return Document.fromJson([
    {'insert': 'Warm-up'},
    {'insert': '\n', 'attributes': {'header': 2}},
    {'insert': 'Look at the picture. '},
    {'insert': 'What has Tom done today?', 'attributes': {'bold': true}},
    {'insert': ' What did he do yesterday? Discuss with your partner.\n'},
    {'insert': 'Grammar rule'},
    {'insert': '\n', 'attributes': {'header': 2}},
    {'insert': 'Present Perfect', 'attributes': {'bold': true}},
    {'insert': ' = have/has + past participle ? linked to '},
    {'insert': 'now', 'attributes': {'italic': true}},
    {'insert': '.\nPast Simple', 'attributes': {'blockquote': true}},
    {'insert': ' = finished action at a specific time (yesterday, in 2019).\n',
      'attributes': {'blockquote': true}},
    {'insert': 'Practice'},
    {'insert': '\n', 'attributes': {'header': 2}},
    {'insert': 'I ______ (visit) London three times.\n',
      'attributes': {'list': 'ordered'}},
    {'insert': 'She ______ (go) to Spain last summer.\n',
      'attributes': {'list': 'ordered'}},
    {'insert': '______ you ever ______ (eat) sushi?\n',
      'attributes': {'list': 'ordered'}},
    {'insert': '\n'},
  ]);
}

// -----------------------------------------------------------------------------
// Screen
// -----------------------------------------------------------------------------

class LessonEditorScreen extends ConsumerStatefulWidget {
  final String classId;              // primary class (URL param)
  final String? lessonId;
  final String? className;
  /// Pre-selected class IDs when coming from home FAB (all classes)
  final List<String>? initialClassIds;

  const LessonEditorScreen({
    super.key,
    required this.classId,
    this.lessonId,
    this.className,
    this.initialClassIds,
  });

  @override
  ConsumerState<LessonEditorScreen> createState() => _LessonEditorState();
}

class _LessonEditorState extends ConsumerState<LessonEditorScreen>
    with SingleTickerProviderStateMixin {

  final _titleCtrl = TextEditingController();
  final _descCtrl  = TextEditingController();
  String _level    = 'B1';
  int    _duration = 55;
  bool   _published = false;

  // -- audience ------------------------------------------------------------
  List<Map<String, dynamic>> _allClasses = [];
  final Set<String> _selectedClassIds = {};
  bool _audienceAll = false;
  /// Display label for the header chip
  String get _audienceLabel {
    if (_audienceAll) return 'All';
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

  late QuillController _quill;
  final _editorFocus  = FocusNode();
  final _scrollCtrl   = ScrollController();
  late final TabController _tab;

  bool _loadingInit    = false;
  bool _saving         = false;
  bool _uploadingCover = false;
  bool _uploadingMedia = false;
  String? _createdLessonId;
  String? _error;
  String? _coverUrl;
  Uint8List? _pendingCoverBytes;
  String? _pendingCoverFilename;

  // -- unsaved tracking -----------------------------------------------------
  bool _hasChanges = false;

  // -- save state machine ----------------------------------------------------
  // null       = never saved (new lesson)
  // 'draft'    = saved as draft
  // 'published'= published
  String? _saveState; // null | 'draft' | 'published'
  bool _generatingAi = false;
  String _aiTopic = '';

  String get _statusLabel {
    if (_saving) return 'Saving…';
    if (_saveState == 'published') return 'Published';
    if (_saveState == 'draft') return 'Draft saved';
    if (_hasChanges) return 'Unsaved changes';
    return 'Not saved';
  }

  Color get _statusColor {
    if (_saveState == 'published') return AppTheme.accentDialogue;
    if (_saveState == 'draft') return AppTheme.primary;
    if (_hasChanges) return AppTheme.accentSpelling;
    return Colors.grey;
  }

  String? get _activeLessonId => widget.lessonId ?? _createdLessonId;

  bool get _isEdit => _activeLessonId != null;

  /// Publish is allowed when title is set and at least one class is selected
  bool get _canPublish => _titleCtrl.text.trim().length > 2;

  /// Already published — show update instead of publish
  bool get _isPublished => _saveState == 'published' || _published;

  @override
  void initState() {
    super.initState();
    _tab   = TabController(length: 2, vsync: this);
    // Audience default: always All
    _audienceAll = true;
    if (widget.initialClassIds != null && widget.initialClassIds!.isNotEmpty) {
      _selectedClassIds.addAll(widget.initialClassIds!);
    }
    _quill = QuillController(
      document:  _buildDefaultDoc(),
      selection: const TextSelection.collapsed(offset: 0),
    );
    _quill.addListener(() => setState(() { _hasChanges = true; }));
    _loadClasses();
    if (_isEdit) _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _quill.dispose();
    _editorFocus.dispose();
    _scrollCtrl.dispose();
    _tab.dispose();
    super.dispose();
  }

  // -- load classes (for audience picker) ----------------------------------

  Future<void> _loadClasses() async {
    try {
      final r = await ref.read(dioProvider).get('/classes/');
      final list = r.data as List<dynamic>;
      setState(() {
        _allClasses = list.map((c) => {
          'id':            c['id'].toString(),
          'name':          c['name'] as String? ?? '',
          'student_count': c['student_count'] ?? 0,
        }).toList();
      });
    } catch (_) {}
  }

  // -- load ------------------------------------------------------------------

  Future<void> _load() async {
    setState(() => _loadingInit = true);
    try {
      final r = await ref.read(dioProvider)
          .get('/classes/${widget.classId}/lessons/${widget.lessonId}/');
      final d = r.data as Map<String, dynamic>;
      _titleCtrl.text = d['title']       ?? '';
      _descCtrl.text  = d['description'] ?? '';
      _published  = d['published']    as bool?   ?? false;
      _level      = d['level']        as String? ?? 'B1';
      _duration   = d['duration_min'] as int?    ?? 55;
      _coverUrl   = d['cover_image']  as String?;
      _saveState  = _published ? 'published' : 'draft';
      _hasChanges = false;

      // Load audience ids
      final audienceIds = (d['audience_ids'] as List<dynamic>? ?? [])
          .map((e) => e.toString())
          .toList();
      _audienceAll = d['audience_all'] as bool? ?? false;
      _selectedClassIds
        ..clear()
        ..addAll(audienceIds.isNotEmpty ? audienceIds : [widget.classId]);

      final blocks = d['blocks'] as List<dynamic>? ?? [];
      if (blocks.isNotEmpty) {
        final raw = blocks[0]['content'] as String? ?? '';
        if (raw.isNotEmpty) {
          try {
            final ops = jsonDecode(raw) as List<dynamic>;
            final doc = Document.fromJson(ops.cast<Map<String, dynamic>>());
            _quill = QuillController(
              document: doc,
              selection: const TextSelection.collapsed(offset: 0),
            );
            _quill.addListener(() => setState(() { _hasChanges = true; }));
          } catch (_) {}
        }
      }
    } catch (_) {
      setState(() => _error = 'Failed to load lesson.');
    } finally {
      setState(() => _loadingInit = false);
    }
  }

  // -- save ------------------------------------------------------------------

  Future<void> _save({required bool publish}) async {
    // Validation
    if (_titleCtrl.text.trim().isEmpty) {
      setState(() => _error = 'Add a title before saving.');
      _tab.animateTo(0);
      return;
    }
    // Warn if publishing an already-published lesson
    if (publish && _isPublished && _hasChanges) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Update published lesson?'),
          content: const Text(
              'Students will see the updated version immediately.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary),
                child: const Text('Update')),
          ],
        ),
      );
      if (ok != true) return;
    }

    setState(() { _saving = true; _error = null; });

    final deltaJson = jsonEncode(_quill.document.toDelta().toJson());
    final audience = _audienceAll ? [] : _selectedClassIds.toList();
    final payload = {
      'title':        _titleCtrl.text.trim(),
      'description':  _descCtrl.text.trim(),
      'blocks': [{'type': 'text', 'content': deltaJson}],
      'published':    publish,
      'audience_all': _audienceAll,
      'audience':     audience,
    };

    try {
      final dio = ref.read(dioProvider);
      String savedLessonId = _activeLessonId ?? '';
      if (_isEdit) {
        await dio.put(
            '/classes/${widget.classId}/lessons/$_activeLessonId/',
            data: payload);
      } else {
        final resp = await dio.post('/classes/${widget.classId}/lessons/', data: payload);
        savedLessonId = resp.data['id']?.toString() ?? '';
        if (savedLessonId.isNotEmpty) {
          _createdLessonId = savedLessonId;
        }
        if (savedLessonId.isNotEmpty &&
            _pendingCoverBytes != null &&
            _pendingCoverFilename != null) {
          _coverUrl = await uploadCoverImage(
            dio,
            endpoint: '/lessons/$savedLessonId/cover/',
            bytes: _pendingCoverBytes!,
            filename: _pendingCoverFilename!,
          );
          _pendingCoverBytes = null;
          _pendingCoverFilename = null;
        }
      }
      if (mounted) {
        setState(() {
          _saveState  = publish ? 'published' : 'draft';
          _hasChanges = false;
          _published  = publish;
        });
        // If draft save ? stay on screen and show snackbar
        // If publish ? pop back with result for navigation
        if (publish) {
          if (widget.classId.isNotEmpty) {
            // From class context ? caller (ClassDetailScreen / FAB) switches to Lessons tab
            context.pop(<String, dynamic>{'published': true, 'tab': 1});
          } else {
            // From global context ? go directly to lessons content page
            context.go('/teacher/lessons?tab=lesson');
          }
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Draft saved'),
              behavior: SnackBarBehavior.floating,
              duration: Duration(seconds: 2),
            ),
          );
        }
      }
    } on DioException catch (e) {
      setState(() =>
          _error = e.response?.data?['detail'] as String? ?? 'Save failed.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // -- back with unsaved changes guard ---------------------------------------

  Future<void> _onBack() async {
    if (!_hasChanges) {
      context.pop();
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Unsaved changes'),
        content: const Text('What would you like to do?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop('discard'),
            child: const Text('Discard',
                style: TextStyle(color: Colors.red)),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(dialogCtx).pop('draft'),
            child: const Text('Save draft'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop('cancel'),
            style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary),
            child: const Text('Keep editing'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'discard') {
      context.pop();
    } else if (choice == 'draft') {
      await _save(publish: false);
    }
    // 'cancel' or null ? stay on screen
  }

  // -- insert block ----------------------------------------------------------

  Future<void> _openPreview() async {
    final previewDoc = Document.fromDelta(_quill.document.toDelta());
    final previewCtrl = QuillController(
      document: previewDoc,
      selection: const TextSelection.collapsed(offset: 0),
      readOnly: true,
    );
    final title = _titleCtrl.text.trim().isEmpty
        ? 'Untitled Lesson'
        : _titleCtrl.text.trim();
    final desc = _descCtrl.text.trim();

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => Scaffold(
          backgroundColor: AppTheme.background,
          appBar: AppBar(
            title: const Text('Lesson Preview',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
          body: Column(children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 16),
              color: AppTheme.warningBg,
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.visibility_outlined,
                      size: 14, color: AppTheme.warningForeground),
                  SizedBox(width: 6),
                  Text(
                    'PREVIEW MODE — Student view',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.warningForeground,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        gradient: AppTheme.headerGradient,
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(
                              _level,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryDark,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              height: 1.2,
                            ),
                          ),
                          if (desc.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              desc,
                              style: TextStyle(
                                color: Colors.white.withAlpha(200),
                                fontSize: 13.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: AppTheme.softShadow,
                      ),
                      child: QuillEditor.basic(
                        controller: previewCtrl,
                        config: QuillEditorConfig(
                          padding: EdgeInsets.zero,
                          autoFocus: false,
                          expands: false,
                          scrollable: false,
                          showCursor: false,
                          customStyles: _buildEditorStyles(ctx),
                          embedBuilders: lessonEmbedBuilders(readOnly: true),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ]),
        ),
      ),
    );
    previewCtrl.dispose();
  }

  Future<void> _insertBlock(_BT bt) async {
    if (bt.label == 'Fill the gaps') {
      final result = await showEditFillGapsDialog(context);
      if (result == null || !mounted) return;
      final index = _quill.selection.baseOffset.clamp(0, _quill.document.length - 1);
      _quill.replaceText(
        index,
        0,
        BlockEmbed('fill_gaps', jsonEncode(result)),
        TextSelection.collapsed(offset: index + 1),
      );
      _quill.replaceText(index + 1, 0, '\n', TextSelection.collapsed(offset: index + 2));
      setState(() => _hasChanges = true);
      return;
    }

    int offset = _quill.selection.baseOffset;
    // ensure we start on a new line
    _quill.document.insert(offset, '\n');
    offset += 1;

    for (final op in bt.ops) {
      final text   = op['insert'] as String? ?? '';
      final attrs  = op['attributes'] as Map<String, dynamic>?;
      if (text.isEmpty) continue;

      _quill.document.insert(offset, text);
      if (attrs != null && attrs.isNotEmpty) {
        for (final entry in attrs.entries) {
          final attr = Attribute.fromKeyValue(entry.key, entry.value);
          if (attr != null) {
            _quill.document.format(offset, text.length, attr);
          }
        }
      }
      offset += text.length;
    }

    _quill.updateSelection(
      TextSelection.collapsed(offset: offset),
      ChangeSource.local,
    );
  }

  // -- section outline -------------------------------------------------------

  List<String> get _sections {
    final out = <String>[];
    for (final op in _quill.document.toDelta().toList()) {
      final insert = op.data;
      if (insert is String) {
        final attrs = op.attributes;
        if (attrs != null && attrs['header'] == 2) {
          final text = insert.replaceAll('\n', '').trim();
          if (text.isNotEmpty) out.add(text);
        }
      }
    }
    return out;
  }

  // -- settings checklist ----------------------------------------------------

  List<({bool ok, String label})> get _checks => [
    (ok: _titleCtrl.text.trim().length > 2, label: 'Title'),
    (ok: _sections.length >= 2,             label: 'At least 2 sections'),
    (ok: _level.isNotEmpty,                 label: 'Level'),
    (ok: _duration > 0,                     label: 'Duration'),
  ];
  int get _done => _checks.where((c) => c.ok).length;

  // -- format helpers --------------------------------------------------------

  bool _isActive(Attribute attr) {
    final style = _quill.getSelectionStyle();
    final val   = style.attributes[attr.key];
    if (val == null) return false;
    // For header: check the specific level
    if (attr.key == Attribute.header.key) return val.value == attr.value;
    // For list: check the specific value ('bullet' or 'ordered')
    if (attr.key == Attribute.list.key) return val.value == attr.value;
    // For toggle attributes (bold, italic, blockquote): just presence
    return true;
  }

  void _toggleFormat(Attribute attr) {
    if (_isActive(attr)) {
      // Pass null value to remove the attribute
      _quill.formatSelection(Attribute.clone(attr, null));
    } else {
      _quill.formatSelection(attr);
    }
  }

  // -------------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (_loadingInit) {
      return Scaffold(backgroundColor: AppTheme.background,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return PopScope(
      canPop: !_hasChanges, // allow immediate pop if nothing changed
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return; // already popped (canPop was true)
        await _onBack();
      },
      child: Scaffold(
        backgroundColor: AppTheme.background,
        body: Stack(
          children: [
            SafeArea(
          child: Column(children: [
            _buildTopBar(),
            if (_error != null) _buildErrorBanner(),
            // -- header card + tabs — toujours visibles, ne bougent pas ------
            _buildHeaderCard(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: _buildTabPills(),
            ),
            Expanded(
              child: AnimatedBuilder(
                animation: _tab,
                builder: (_, __) => IndexedStack(
                  index: _tab.index,
                  children: [_buildContentTab(), _buildSettingsTab()],
                ),
              ),
            ),
            _buildBottomToolbar(),
          ]),
        ),
            if (_generatingAi)
              Positioned.fill(
                child: AiGenerationOverlay(
                  kind: AiGenerationKind.lesson,
                  topic: _aiTopic,
                  badgeText: _level,
                ),
              ),
          ],
        ),
      ),
    );
  }

  // --- Top bar --------------------------------------------------------------

  Widget _buildTopBar() {
    final canPublish = _canPublish;
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(children: [
        IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded,
              size: 19, color: AppTheme.primaryDark),
          onPressed: _onBack,
          splashRadius: 20,
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_isEdit ? 'Edit lesson' : 'New lesson',
                style: const TextStyle(fontSize: 16,
                    fontWeight: FontWeight.bold, color: AppTheme.primaryDark)),
            Row(children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                width: 7, height: 7,
                decoration: BoxDecoration(
                    color: _statusColor, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                child: Text(_statusLabel,
                    key: ValueKey(_statusLabel),
                    style: TextStyle(fontSize: 11, color: _statusColor)),
              ),
            ]),
          ]),
        ),
        if (_saving)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(width: 22, height: 22,
                child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else ...[
          // Save draft button (only when there are changes and not yet published)
          if (_hasChanges && !_isPublished)
            TextButton(
              onPressed: () => _save(publish: false),
              style: TextButton.styleFrom(
                foregroundColor: AppTheme.mutedForeground,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('Save', style: TextStyle(fontSize: 13)),
            ),
          // Preview eye button (before Publish)
          IconButton(
            tooltip: 'Preview lesson',
            icon: const Icon(Icons.visibility_outlined,
                size: 21, color: AppTheme.primaryDark),
            onPressed: _openPreview,
            splashRadius: 20,
          ),
          const SizedBox(width: 2),
          // Publish / Update button
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilledButton(
              onPressed: canPublish ? () => _save(publish: true) : null,
              style: FilledButton.styleFrom(
                backgroundColor: canPublish
                    ? AppTheme.primary
                    : AppTheme.border,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
                textStyle: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600),
              ),
              child: Text(_isPublished ? 'Update' : 'Publish'),
            ),
          ),
        ],
      ]),
    );
  }

  // --- Error banner ----------------------------------------------------------

  Widget _buildErrorBanner() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        border: Border.all(color: Colors.red.shade200),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        const Icon(Icons.error_outline_rounded, color: Colors.red, size: 16),
        const SizedBox(width: 8),
        Expanded(child: Text(_error!,
            style: const TextStyle(color: Colors.red, fontSize: 13))),
        GestureDetector(
          onTap: () => setState(() => _error = null),
          child: const Icon(Icons.close_rounded, color: Colors.red, size: 16),
        ),
      ]),
    );
  }

  // --- Content tab ----------------------------------------------------------

  Future<void> _clearEditorContent() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Clear content?'),
        content: const Text(
            'This will empty the lesson editor so you can start from scratch.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Clear', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    final len = _quill.document.length;
    if (len > 1) {
      _quill.replaceText(
        0,
        len - 1,
        '',
        const TextSelection.collapsed(offset: 0),
      );
    }
  }

  Widget _buildContentTab() {
    final sections = _sections;
    final hasContent = _quill.document.toPlainText().trim().isNotEmpty;
    return Column(children: [
      if (sections.isNotEmpty) _buildSectionStepper(sections),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(
                  color: Color(0x14000000), blurRadius: 12, offset: Offset(0, 3))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28),
              child: Stack(children: [
                QuillEditor(
                  controller:       _quill,
                  focusNode:        _editorFocus,
                  scrollController: _scrollCtrl,
                  config: QuillEditorConfig(
                    scrollable:    true,
                    padding:       const EdgeInsets.fromLTRB(20, 14, 20, 80),
                    autoFocus:     false,
                    expands:       true,
                    placeholder:   'Start writing, or tap + to add a block…',
                    customStyles:  _buildEditorStyles(context),
                    embedBuilders: lessonEmbedBuilders(readOnly: false),
                  ),
                ),
                if (hasContent)
                  Positioned(
                    top: 10,
                    right: 12,
                    child: Material(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(50),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(50),
                        onTap: _clearEditorContent,
                        child: const Padding(
                          padding:
                              EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.cleaning_services_outlined,
                                  size: 13, color: Color(0xFF64748B)),
                              SizedBox(width: 4),
                              Text(
                                'Clear',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  DefaultStyles _buildEditorStyles(BuildContext context) {
    return DefaultStyles(
      h2: DefaultTextBlockStyle(
        const TextStyle(fontSize: 18, fontWeight: FontWeight.w900,
            color: AppTheme.primaryDark, height: 1.25),
        HorizontalSpacing.zero,
        const VerticalSpacing(16, 4),
        VerticalSpacing.zero,
        null,
      ),
      h3: DefaultTextBlockStyle(
        const TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
            color: AppTheme.primary, height: 1.3),
        HorizontalSpacing.zero,
        const VerticalSpacing(10, 2),
        VerticalSpacing.zero,
        null,
      ),
      paragraph: DefaultTextBlockStyle(
        const TextStyle(fontSize: 15, height: 1.7, color: AppTheme.primaryDark),
        HorizontalSpacing.zero,
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      bold:   const TextStyle(fontWeight: FontWeight.bold),
      italic: const TextStyle(fontStyle: FontStyle.italic),
      placeHolder: DefaultTextBlockStyle(
        const TextStyle(fontSize: 15, color: AppTheme.mutedForeground, height: 1.7),
        HorizontalSpacing.zero,
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
      ),
      quote: DefaultTextBlockStyle(
        const TextStyle(fontSize: 14, height: 1.65, color: AppTheme.primaryDark),
        HorizontalSpacing.zero,
        const VerticalSpacing(8, 8),
        VerticalSpacing.zero,
        BoxDecoration(
          color: AppTheme.secondary,
          borderRadius: const BorderRadius.only(
            topRight: Radius.circular(8), bottomRight: Radius.circular(8)),
          border: const Border(left: BorderSide(color: AppTheme.accentGrammar, width: 4)),
        ),
      ),
      lists: DefaultListBlockStyle(
        const TextStyle(fontSize: 15, height: 1.7, color: AppTheme.primaryDark),
        HorizontalSpacing.zero,
        VerticalSpacing.zero,
        VerticalSpacing.zero,
        null,
        null,
      ),
    );
  }

  Future<String?> _ensureLessonIdForMedia() async {
    if (_activeLessonId != null) return _activeLessonId;
    if (_titleCtrl.text.trim().isEmpty) {
      _titleCtrl.text = 'Untitled Lesson';
    }
    final dio = ref.read(dioProvider);
    final deltaJson = jsonEncode(_quill.document.toDelta().toJson());
    final audience = _audienceAll ? [] : _selectedClassIds.toList();
    final resp = await dio.post('/classes/${widget.classId}/lessons/', data: {
      'title':        _titleCtrl.text.trim(),
      'description':  _descCtrl.text.trim(),
      'blocks':       [{'type': 'text', 'content': deltaJson}],
      'published':    false,
      'audience_all': _audienceAll,
      'audience':     audience,
    });
    final id = resp.data['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    setState(() {
      _createdLessonId = id;
      _saveState ??= 'draft';
    });
    return id;
  }

  Future<void> _pickAndInsertMedia({required bool isImage}) async {
    if (_uploadingMedia) return;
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
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('File exceeds the 15 MB limit.'),
            backgroundColor: AppTheme.destructive,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    setState(() => _uploadingMedia = true);
    try {
      final lessonId = await _ensureLessonIdForMedia();
      if (lessonId == null) return;
      final dio = ref.read(dioProvider);
      final data = await uploadAttachment(
        dio,
        endpoint: '/lessons/$lessonId/attachments/',
        bytes: bytes,
        filename: file.name,
      );
      if (data == null || !mounted) return;
      final url = data['url'] as String? ?? '';
      if (url.isEmpty) return;

      final index = _quill.selection.baseOffset.clamp(0, _quill.document.length - 1);
      if (isImage) {
        _quill.replaceText(
          index,
          0,
          BlockEmbed.image(url),
          TextSelection.collapsed(offset: index + 1),
        );
        _quill.replaceText(index + 1, 0, '\n', TextSelection.collapsed(offset: index + 2));
      } else {
        final payload = jsonEncode({
          'url': url,
          'name': data['name'] ?? file.name,
          'size': data['file_size'] ?? bytes.length,
        });
        _quill.replaceText(
          index,
          0,
          BlockEmbed('attachment', payload),
          TextSelection.collapsed(offset: index + 1),
        );
        _quill.replaceText(index + 1, 0, '\n', TextSelection.collapsed(offset: index + 2));
      }
      setState(() => _hasChanges = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Upload failed: $e'),
            backgroundColor: AppTheme.destructive,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingMedia = false);
    }
  }

  Future<void> _onCoverPicked(Uint8List bytes, String filename) async {
    if (!_isEdit) {
      setState(() {
        _pendingCoverBytes = bytes;
        _pendingCoverFilename = filename;
        _hasChanges = true;
      });
      return;
    }
    setState(() => _uploadingCover = true);
    try {
      final url = await uploadCoverImage(
        ref.read(dioProvider),
        endpoint: '/lessons/${widget.lessonId}/cover/',
        bytes: bytes,
        filename: filename,
      );
      if (mounted) {
        setState(() {
          _coverUrl = url;
          _pendingCoverBytes = null;
          _pendingCoverFilename = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Failed to upload cover image.');
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _onCoverRemoved() async {
    if (!_isEdit) {
      setState(() {
        _pendingCoverBytes = null;
        _pendingCoverFilename = null;
        _coverUrl = null;
      });
      return;
    }
    setState(() => _uploadingCover = true);
    try {
      await deleteCoverImage(
        ref.read(dioProvider),
        endpoint: '/lessons/${widget.lessonId}/cover/',
      );
      if (mounted) {
        setState(() {
          _coverUrl = null;
          _pendingCoverBytes = null;
          _pendingCoverFilename = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Failed to remove cover image.');
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  // --- Settings tab ---------------------------------------------------------

  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _SettingTile(
          label: 'Article cover image',
          child: CoverPickerCard(
            imageUrl: _coverUrl,
            localBytes: _pendingCoverBytes,
            fallbackGradient: CoverGradients.lesson,
            fallbackIcon: Icons.menu_book_rounded,
            uploading: _uploadingCover,
            onPicked: _onCoverPicked,
            onRemoved: _onCoverRemoved,
          ),
        ),
        const SizedBox(height: 14),
        // checklist
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8)],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.checklist_rounded, size: 18, color: AppTheme.primary),
              const SizedBox(width: 8),
              const Text('Ready to publish?',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14,
                      color: AppTheme.primaryDark)),
              const Spacer(),
              Text('$_done/${_checks.length}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold,
                      color: Colors.grey)),
            ]),
            const SizedBox(height: 12),
            for (final c in _checks)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Icon(
                    c.ok ? Icons.check_circle_rounded
                         : Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: c.ok ? AppTheme.accentDialogue
                                : AppTheme.border,
                  ),
                  const SizedBox(width: 8),
                  Text(c.label,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600,
                          color: c.ok ? AppTheme.primaryDark
                                      : AppTheme.border)),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        // -- Audience ----------------------------------------------------
        _SettingTile(
          label: 'Audience',
          child: _allClasses.isEmpty
              ? const Center(child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: CircularProgressIndicator(strokeWidth: 2)))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  // ALL toggle
                  GestureDetector(
                    onTap: () => setState(() => _audienceAll = !_audienceAll),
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
                              ? AppTheme.accentDialogue
                              : AppTheme.border,
                          width: 1.5,
                        ),
                      ),
                      child: Row(children: [
                        Container(
                          width: 34, height: 34,
                          decoration: BoxDecoration(
                            color: _audienceAll
                                ? AppTheme.accentDialogue
                                : AppTheme.surfaceSuccess,
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(Icons.groups_rounded,
                              color: _audienceAll
                                  ? Colors.white
                                  : AppTheme.accentDialogue,
                              size: 18),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text('All classes',
                                style: TextStyle(fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.primaryDark)),
                            Text('Including future classes',
                                style: TextStyle(fontSize: 11,
                                    color: Colors.grey)),
                          ],
                        )),
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 22, height: 22,
                          decoration: BoxDecoration(
                            color: _audienceAll
                                ? AppTheme.accentDialogue
                                : Colors.transparent,
                            border: Border.all(
                              color: _audienceAll
                                  ? AppTheme.accentDialogue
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
                  if (!_audienceAll) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(children: [
                        const Expanded(child: Divider()),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text('or choose classes',
                              style: TextStyle(fontSize: 11,
                                  color: Colors.grey.shade500)),
                        ),
                        const Expanded(child: Divider()),
                      ]),
                    ),
                    // Individual classes
                    for (final c in _allClasses)
                      GestureDetector(
                        onTap: () => setState(() {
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
                                ? AppTheme.surfaceAltAccent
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
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(c['name'] as String,
                                    style: const TextStyle(fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.primaryDark)),
                                Text('${c['student_count']} students',
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.grey)),
                              ],
                            )),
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
                ]),
        ),
        const SizedBox(height: 14),
        // Level
        _SettingTile(
          label: 'Level (CEFR)',
          child: Row(children: [
            for (final l in ['A1', 'A2', 'B1', 'B2', 'C1'])
              Expanded(
                child: GestureDetector(
                  onTap: () => setState(() => _level = l),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      gradient: _level == l
                          ? AppTheme.headerGradient
                          : null,
                      color: _level == l ? null : AppTheme.surfaceAlt,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: _level == l ? AppTheme.softShadow : [],
                    ),
                    alignment: Alignment.center,
                    child: Text(l,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w900,
                            color: _level == l ? Colors.white
                                               : AppTheme.mutedForeground)),
                  ),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 14),
        // Duration
        _SettingTile(
          label: 'Duration  •  $_duration min',
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor:   AppTheme.primary,
              thumbColor:         AppTheme.primary,
              inactiveTrackColor: AppTheme.emptyIcon,
              trackHeight: 4,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
            ),
            child: Slider(
              value: _duration.toDouble(),
              min: 15, max: 120, divisions: 21,
              onChanged: (v) => setState(() => _duration = v.round()),
            ),
          ),
        ),
        const SizedBox(height: 28),
        // -- Save draft (hidden if already published with no changes) -----
        if (!_isPublished || _hasChanges)
          OutlinedButton.icon(
            onPressed: (_saving || _isPublished)
                ? null
                : () => _save(publish: false),
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('Save draft'),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.primary,
              side: const BorderSide(color: AppTheme.primary),
              minimumSize: const Size(double.infinity, 50),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              textStyle: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w600),
            ),
          ),
        if (!_isPublished || _hasChanges) const SizedBox(height: 10),
        // -- Publish / Update ---------------------------------------------
        FilledButton.icon(
          onPressed: (_saving || !_canPublish) ? null : () => _save(publish: true),
          icon: Icon(_isPublished
              ? Icons.update_rounded
              : Icons.publish_rounded,
              size: 18),
          label: Text(_isPublished ? 'Update lesson' : 'Publish lesson'),
          style: FilledButton.styleFrom(
            backgroundColor: _canPublish
                ? AppTheme.primary
                : AppTheme.border,
            minimumSize: const Size(double.infinity, 50),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            textStyle: const TextStyle(
                fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        // -- Publish blocked hint -----------------------------------------
        if (!_canPublish) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.warningBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.warningBorder),
            ),
            child: Row(children: [
              Icon(Icons.info_outline_rounded,
                  color: AppTheme.warningForeground, size: 16),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _titleCtrl.text.trim().length <= 2
                      ? 'Add a title to publish'
                      : 'Select at least one class to publish',
                  style: const TextStyle(
                      fontSize: 12, color: AppTheme.warningForeground),
                ),
              ),
            ]),
          ),
        ],
      ],
    );
  }

  // --- Lesson header card ---------------------------------------------------

  Widget _buildHeaderCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: AppTheme.headerGradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppTheme.elevatedShadow,
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // -- chips row -----------------------------------------------------
        Wrap(spacing: 6, runSpacing: 6, children: [
          // level chip — fond blanc, texte primary (comme la référence)
          GestureDetector(
            onTap: _pickLevel,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _level,
                style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w900,
                  color: AppTheme.primaryDark,
                ),
              ),
            ),
          ),
          // audience chip
          GestureDetector(
            onTap: _pickClass,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _audienceAll
                    ? AppTheme.accentDialogue.withAlpha(60)
                    : Colors.white.withAlpha(50),
                borderRadius: BorderRadius.circular(20),
                border: _audienceAll
                    ? Border.all(color: AppTheme.accentDialogue.withAlpha(120))
                    : null,
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(
                  _audienceAll ? Icons.groups_rounded : Icons.group_outlined,
                  size: 12, color: Colors.white,
                ),
                const SizedBox(width: 4),
                Text(
                  _audienceLabel,
                  style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.expand_more_rounded,
                    size: 13, color: Colors.white70),
              ]),
            ),
          ),
          // AI Generate chip
          GestureDetector(
            onTap: _showAiGenerateDialog,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(42),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.amberAccent.withAlpha(160)),
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.auto_awesome_rounded, size: 12, color: Colors.amberAccent),
                SizedBox(width: 4),
                Text(
                  'AI Generate',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ]),
            ),
          ),
          // duration chip — fond blanc/20 + icône horloge
          GestureDetector(
            onTap: _pickDuration,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(50),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.access_time_rounded, size: 12, color: Colors.white),
                const SizedBox(width: 4),
                Text(
                  '$_duration min',
                  style: const TextStyle(
                    fontSize: 12, fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ]),
            ),
          ),
        ]),

        // -- title field ---------------------------------------------------
        const SizedBox(height: 18),
        TextField(
          controller: _titleCtrl,
          onChanged: (_) => setState(() { _hasChanges = true; }),
          style: const TextStyle(
            color: Colors.white,
            fontSize: 26,
            fontWeight: FontWeight.w900,
            height: 1.2,
            letterSpacing: -0.3,
          ),
          decoration: const InputDecoration(
            hintText: 'Lesson title',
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
          maxLength: 80,
          buildCounter: (context, {required currentLength, required isFocused, maxLength}) =>
              isFocused
                  ? Text(
                      '$currentLength/$maxLength',
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 11),
                    )
                  : null,
        ),

        // -- description field ---------------------------------------------
        const SizedBox(height: 6),
        TextField(
          controller: _descCtrl,
          onChanged: (_) => setState(() { _hasChanges = true; }),
          style: TextStyle(
            color: Colors.white.withAlpha(230),
            fontSize: 14,
            height: 1.5,
          ),
          decoration: const InputDecoration(
            hintText: 'What will students learn?',
            hintStyle: TextStyle(
              color: Colors.white38,
              fontSize: 14,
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
          maxLength: 160,
          buildCounter: (context, {required currentLength, required isFocused, maxLength}) =>
              isFocused
                  ? Text(
                      '$currentLength/$maxLength',
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 11),
                    )
                  : null,
        ),
      ]),
    );
  }

  // --- Tab pills ------------------------------------------------------------

  Widget _buildTabPills() {
    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: AppTheme.secondary,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(children: [
        _Pill(label: 'Content',  active: _tab.index == 0,
            onTap: () => setState(() => _tab.index = 0)),
        _PillSettings(
          count: _done, total: _checks.length,
          active: _tab.index == 1,
          onTap: () => setState(() => _tab.index = 1),
        ),
      ]),
    );
  }

  // --- Section stepper -----------------------------------------------------

  Widget _buildSectionStepper(List<String> sections) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        itemCount: sections.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (_, i) => _StepChip(index: i, label: sections[i]),
      ),
    );
  }

  // --- Bottom toolbar -------------------------------------------------------

  Widget _buildBottomToolbar() {
    return Container(
      padding: EdgeInsets.only(
        left: 10, right: 10, top: 8,
        bottom: 8,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: Row(children: [
        // + FAB
        GestureDetector(
          onTap: _showBlockPicker,
          child: Container(
            width: 40, height: 40,
            decoration: BoxDecoration(
                color: AppTheme.primary, shape: BoxShape.circle),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 22),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              _TBtn(icon: Icons.undo_rounded,
                  enabled: _quill.hasUndo, onTap: _quill.undo),
              _TBtn(icon: Icons.redo_rounded,
                  enabled: _quill.hasRedo, onTap: _quill.redo),
              _div(),
              _TBtn(label: '¶',
                  onTap: () => _quill.formatSelection(
                      const HeaderAttribute(level: null))),
              _TBtn(label: 'H2',
                  active: _isActive(const HeaderAttribute(level: 2)),
                  onTap: () => _toggleFormat(const HeaderAttribute(level: 2))),
              _TBtn(label: 'H3',
                  active: _isActive(const HeaderAttribute(level: 3)),
                  onTap: () => _toggleFormat(const HeaderAttribute(level: 3))),
              _div(),
              _TBtn(label: 'B', bold: true,
                  active: _isActive(const BoldAttribute()),
                  onTap: () => _toggleFormat(const BoldAttribute())),
              _TBtn(label: 'I', italic: true,
                  active: _isActive(const ItalicAttribute()),
                  onTap: () => _toggleFormat(const ItalicAttribute())),
              _div(),
              _TBtn(icon: Icons.format_list_bulleted_rounded,
                  active: _isActive(const ListAttribute('bullet')),
                  onTap: () => _toggleFormat(const ListAttribute('bullet'))),
              _TBtn(icon: Icons.format_list_numbered_rounded,
                  active: _isActive(const ListAttribute('ordered')),
                  onTap: () => _toggleFormat(const ListAttribute('ordered'))),
              _TBtn(icon: Icons.format_quote_rounded,
                  active: _isActive(const BlockQuoteAttribute()),
                  onTap: () => _toggleFormat(const BlockQuoteAttribute())),
              _div(),
              if (_uploadingMedia)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else ...[
                _TBtn(
                  icon: Icons.image_outlined,
                  onTap: () => _pickAndInsertMedia(isImage: true),
                ),
                _TBtn(
                  icon: Icons.attach_file_rounded,
                  onTap: () => _pickAndInsertMedia(isImage: false),
                ),
              ],
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _div() => Container(
      height: 24, width: 1,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: AppTheme.border);

  Widget _TBtn({
    IconData? icon, String? label,
    bool bold = false, bool italic = false,
    bool active = false, bool enabled = true,
    required VoidCallback onTap,
  }) {
    final color = !enabled
        ? AppTheme.border
        : active ? AppTheme.primary : AppTheme.mutedForeground;
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 38, height: 38,
        margin: const EdgeInsets.symmetric(horizontal: 1),
        decoration: BoxDecoration(
          color: active ? AppTheme.surfaceAltAccent : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: icon != null
            ? Icon(icon, size: 18, color: color)
            : Text(label!,
                style: TextStyle(fontSize: 13, color: color,
                    fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
                    fontStyle: italic ? FontStyle.italic : FontStyle.normal)),
      ),
    );
  }

  // --- Block picker ---------------------------------------------------------

  void _showBlockPicker() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: AppTheme.muted,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
        child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start, children: [
          Center(child: Container(width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2)))),
          const SizedBox(height: 20),
          const Text('Add a block',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900,
                  color: AppTheme.primaryDark)),
          const Text('Added at the end of your lesson',
              style: TextStyle(fontSize: 13, color: Colors.grey)),
          const SizedBox(height: 18),
          GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.1,
            children: [
              ..._kBlocks.map((bt) => _blockPickerTile(
                    icon: bt.icon,
                    color: bt.color,
                    label: bt.label,
                    description: bt.description,
                    onTap: () {
                      Navigator.pop(context);
                      _insertBlock(bt);
                    },
                  )),
              _blockPickerTile(
                icon: Icons.image_outlined,
                color: AppTheme.primary,
                label: 'Image',
                description: 'Insert photo or chart',
                onTap: () {
                  Navigator.pop(context);
                  _pickAndInsertMedia(isImage: true);
                },
              ),
              _blockPickerTile(
                icon: Icons.attach_file_rounded,
                color: AppTheme.accentReading,
                label: 'Document',
                description: 'PDF, PPT, Word, Excel',
                onTap: () {
                  Navigator.pop(context);
                  _pickAndInsertMedia(isImage: false);
                },
              ),
            ],
          ),
        ]),
      ),
    );
  }

  Widget _blockPickerTile({
    required IconData icon,
    required Color color,
    required String label,
    required String description,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
                color: Color(0x0A000000), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
                color: color.withAlpha(26),
                borderRadius: BorderRadius.circular(10)),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 10),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                Text(label,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryDark),
                    overflow: TextOverflow.ellipsis),
                Text(description,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                    overflow: TextOverflow.ellipsis),
              ])),
        ]),
      ),
    );
  }

  // --- AI Lesson Generator --------------------------------------------------

  Future<void> _showAiGenerateDialog() async {
    final desc = await showDialog<String>(
      context: context,
      builder: (_) => const _AiLessonGeneratorDialog(),
    );
    if (desc == null || !mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();

    setState(() {
      _generatingAi = true;
      _aiTopic = desc;
      _error = null;
    });
    try {
      final resp = await ref.read(dioProvider).post(
        '/lessons/generate/',
        data: {'description': desc, 'level': _level},
      );
      final data = Map<String, dynamic>.from(resp.data as Map);
      if (!mounted) return;
      _applyAiLesson(data, _level);
    } on DioException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.response?.data?['detail']?.toString() ??
            'AI generation failed.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'AI generation failed: $e');
    } finally {
      if (mounted) setState(() => _generatingAi = false);
    }
  }

  void _applyAiLesson(Map<String, dynamic> data, String level) {
    final ops = <Map<String, dynamic>>[];
    final sections = (data['sections'] as List<dynamic>? ?? []);

    for (final raw in sections) {
      if (raw is! Map) continue;
      final s = Map<String, dynamic>.from(raw);
      final type = s['type'] as String? ?? 'section';
      final title = s['title'] as String? ?? '';

      if (type == 'fill_gaps') {
        final items = (s['items'] as List<dynamic>? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        if (items.isNotEmpty) {
          ops.add({
            'insert': {
              'fill_gaps': jsonEncode({
                'title': title.isEmpty ? 'Fill the gaps' : title,
                'items': items,
              }),
            },
          });
          ops.add({'insert': '\n'});
        }
        continue;
      }

      if (title.isNotEmpty) {
        ops.add({'insert': title});
        ops.add({'insert': '\n', 'attributes': {'header': 2}});
      }

      if (type == 'grammar') {
        final rule = s['rule'] as String? ?? '';
        if (rule.isNotEmpty) {
          ops.add({'insert': rule});
          ops.add({'insert': '\n', 'attributes': {'blockquote': true}});
        }
      } else if (type == 'vocabulary') {
        final items = (s['items'] as List<dynamic>? ?? []);
        for (final item in items) {
          if (item is! Map) continue;
          final word = item['word']?.toString() ?? '';
          final def = item['definition']?.toString() ?? '';
          if (word.isEmpty) continue;
          ops.add({'insert': word, 'attributes': {'bold': true}});
          if (def.isNotEmpty) ops.add({'insert': ' — $def'});
          ops.add({'insert': '\n', 'attributes': {'list': 'bullet'}});
        }
      } else if (type == 'dialogue') {
        final lines = (s['lines'] as List<dynamic>? ?? []);
        for (final line in lines) {
          if (line is! Map) continue;
          final sp = line['speaker']?.toString() ?? 'A';
          final txt = line['text']?.toString() ?? '';
          ops.add({'insert': '$sp: ', 'attributes': {'bold': true}});
          ops.add({'insert': '$txt\n'});
        }
      } else if (type == 'reading') {
        final text = s['text'] as String? ?? '';
        if (text.isNotEmpty) ops.add({'insert': '$text\n'});
        final questions = (s['questions'] as List<dynamic>? ?? []);
        for (final q in questions) {
          ops.add({'insert': q.toString()});
          ops.add({'insert': '\n', 'attributes': {'list': 'ordered'}});
        }
      } else {
        final body = s['body'] as String? ?? '';
        if (body.isNotEmpty) ops.add({'insert': '$body\n'});
      }
    }

    if (ops.isEmpty) return;

    final doc = Document.fromJson(ops);
    setState(() {
      final newTitle = data['title'] as String? ?? '';
      final newDesc = data['description'] as String? ?? '';
      if (newTitle.isNotEmpty) _titleCtrl.text = newTitle;
      if (newDesc.isNotEmpty) _descCtrl.text = newDesc;
      _level = level;
      _quill.document = doc;
      _hasChanges = true;
    });
  }

  // --- Pickers --------------------------------------------------------------

  void _pickClass() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void toggle(void Function() fn) {
            setSheet(fn);
            setState(() {});
          }

          return Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            padding: EdgeInsets.fromLTRB(
                20, 14, 20, MediaQuery.of(ctx).padding.bottom + 24),
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 40, height: 4,
                    decoration: BoxDecoration(color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2))),
                const SizedBox(height: 16),
                const Row(children: [
                  Icon(Icons.groups_rounded, color: AppTheme.primary, size: 20),
                  SizedBox(width: 8),
                  Text('Audience',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold,
                          color: AppTheme.primaryDark)),
                ]),
                const SizedBox(height: 14),

                // -- ALL --------------------------------------------------
                InkWell(
                  onTap: () => toggle(() => _audienceAll = !_audienceAll),
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: _audienceAll
                          ? AppTheme.surfaceSuccess : AppTheme.surfaceAlt,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _audienceAll
                            ? AppTheme.accentDialogue : AppTheme.border,
                        width: 1.5,
                      ),
                    ),
                    child: Row(children: [
                      Container(
                        width: 36, height: 36,
                        decoration: BoxDecoration(
                          color: _audienceAll
                              ? AppTheme.accentDialogue : AppTheme.surfaceSuccess,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(Icons.groups_rounded,
                            color: _audienceAll
                                ? Colors.white : AppTheme.accentDialogue,
                            size: 18),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('All classes',
                              style: TextStyle(fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryDark)),
                          Text('Including future classes',
                              style: TextStyle(fontSize: 11, color: Colors.grey)),
                        ],
                      )),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 22, height: 22,
                        decoration: BoxDecoration(
                          color: _audienceAll
                              ? AppTheme.accentDialogue : Colors.transparent,
                          border: Border.all(
                            color: _audienceAll
                                ? AppTheme.accentDialogue : AppTheme.border,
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

                // -- Divider ----------------------------------------------
                if (_allClasses.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(children: [
                      const Expanded(child: Divider()),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text('or specific classes',
                            style: TextStyle(
                                fontSize: 11, color: Colors.grey.shade500)),
                      ),
                      const Expanded(child: Divider()),
                    ]),
                  ),
                  for (final c in _allClasses)
                    InkWell(
                      onTap: () => toggle(() {
                        _audienceAll = false;
                        final id = c['id'] as String;
                        if (_selectedClassIds.contains(id)) {
                          _selectedClassIds.remove(id);
                        } else {
                          _selectedClassIds.add(id);
                        }
                      }),
                      borderRadius: BorderRadius.circular(14),
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 200),
                        opacity: _audienceAll ? 0.4 : 1.0,
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            color: _selectedClassIds.contains(c['id'])
                                ? AppTheme.surfaceAltAccent : AppTheme.surfaceAlt,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _selectedClassIds.contains(c['id'])
                                  ? AppTheme.primary : AppTheme.border,
                              width: 1.5,
                            ),
                          ),
                          child: Row(children: [
                            Container(
                              width: 36, height: 36,
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceAltAccent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(Icons.class_rounded,
                                  color: AppTheme.primary, size: 18),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(c['name'] as String,
                                    style: const TextStyle(fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.primaryDark)),
                                Text('${c['student_count']} students',
                                    style: const TextStyle(
                                        fontSize: 11, color: Colors.grey)),
                              ],
                            )),
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 150),
                              width: 22, height: 22,
                              decoration: BoxDecoration(
                                color: _selectedClassIds.contains(c['id'])
                                    ? AppTheme.primary : Colors.transparent,
                                border: Border.all(
                                  color: _selectedClassIds.contains(c['id'])
                                      ? AppTheme.primary : AppTheme.border,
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
                    ),
                ],

                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  child: Text(_audienceAll
                      ? 'All ?'
                      : _selectedClassIds.isEmpty
                          ? 'Select at least one'
                          : 'OK (${_selectedClassIds.length})'),
                ),
              ]),
            ),
          );
        },
      ),
    );
  }

  void _pickLevel() {
    final levels = [
      ('A1', 'Beginner'), ('A2', 'Elementary'),
      ('B1', 'Intermediate B1'), ('B2', 'Upper-Intermediate'),
      ('C1', 'Advanced'),
    ];
    _showSimplePicker(
      title: 'Select level',
      items: levels.map((l) => '${l.$1}  ${l.$2}').toList(),
      selected: levels.indexWhere((l) => l.$1 == _level),
      onSelect: (i) => setState(() => _level = levels[i].$1),
    );
  }

  void _pickDuration() {
    const opts = [15, 30, 45, 55, 60, 75, 90];
    _showSimplePicker(
      title: 'Duration (minutes)',
      items: opts.map((d) => '$d min').toList(),
      selected: opts.indexOf(_duration).clamp(0, opts.length - 1),
      onSelect: (i) => setState(() => _duration = opts[i]),
    );
  }

  void _showSimplePicker({
    required String title,
    required List<String> items,
    required int selected,
    required ValueChanged<int> onSelect,
  }) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 16),
          Text(title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark)),
          const SizedBox(height: 8),
          for (int i = 0; i < items.length; i++)
            InkWell(
              onTap: () { onSelect(i); Navigator.pop(context); },
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 6),
                child: Row(children: [
                  Expanded(child: Text(items[i],
                      style: TextStyle(fontSize: 15,
                          color: i == selected
                              ? AppTheme.primary : AppTheme.primaryDark,
                          fontWeight: i == selected
                              ? FontWeight.bold : FontWeight.normal))),
                  if (i == selected)
                    Icon(Icons.check_rounded,
                        color: AppTheme.primary, size: 18),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Small reusable widgets
// -----------------------------------------------------------------------------

// ignore: unused_element
class _HChip extends StatelessWidget {
  final Widget child;
  final VoidCallback onTap;
  const _HChip({required this.child, required this.onTap});
  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: Colors.white.withAlpha(35),
          borderRadius: BorderRadius.circular(20)),
      child: child,
    ),
  );
}

class _Pill extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _Pill({required this.label, required this.active, required this.onTap});
  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          boxShadow: active
              ? [const BoxShadow(color: Color(0x14000000), blurRadius: 6)] : [],
        ),
        alignment: Alignment.center,
        child: Text(label, style: TextStyle(fontSize: 13,
            fontWeight: FontWeight.w600,
            color: active ? AppTheme.primary : AppTheme.mutedForeground)),
      ),
    ),
  );
}

class _PillSettings extends StatelessWidget {
  final int count, total;
  final bool active;
  final VoidCallback onTap;
  const _PillSettings({required this.count, required this.total,
      required this.active, required this.onTap});
  @override
  Widget build(BuildContext context) => Expanded(
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        margin: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: active ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          boxShadow: active
              ? [const BoxShadow(color: Color(0x14000000), blurRadius: 6)] : [],
        ),
        alignment: Alignment.center,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('Settings', style: TextStyle(fontSize: 13,
              fontWeight: FontWeight.w600,
              color: active ? AppTheme.primary : AppTheme.mutedForeground)),
          const SizedBox(width: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
                color: AppTheme.accentDialogue,
                borderRadius: BorderRadius.circular(10)),
            child: Text('$count/$total',
                style: const TextStyle(fontSize: 10,
                    fontWeight: FontWeight.bold, color: Colors.white)),
          ),
        ]),
      ),
    ),
  );
}

class _StepChip extends StatelessWidget {
  final int index;
  final String label;
  const _StepChip({required this.index, required this.label});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.border)),
    child: Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: 18, height: 18,
        decoration: BoxDecoration(
            color: AppTheme.accentGrammar, shape: BoxShape.circle),
        alignment: Alignment.center,
        child: Text('${index + 1}',
            style: const TextStyle(fontSize: 10, color: Colors.white,
                fontWeight: FontWeight.bold)),
      ),
      const SizedBox(width: 6),
      Text(label, style: const TextStyle(fontSize: 12,
          fontWeight: FontWeight.w600, color: AppTheme.primaryDark)),
    ]),
  );
}

class _SettingTile extends StatelessWidget {
  final String label;
  final Widget child;
  const _SettingTile({required this.label, required this.child});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
        color: Colors.white, borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x08000000), blurRadius: 8)]),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: const TextStyle(fontSize: 13,
          fontWeight: FontWeight.w700, color: AppTheme.primaryDark)),
      const SizedBox(height: 12),
      child,
    ]),
  );
}


class _AiLessonGeneratorDialog extends StatefulWidget {
  const _AiLessonGeneratorDialog();

  @override
  State<_AiLessonGeneratorDialog> createState() =>
      _AiLessonGeneratorDialogState();
}

class _AiLessonGeneratorDialogState extends State<_AiLessonGeneratorDialog> {
  final _promptCtrl = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  void _submit() {
    final desc = _promptCtrl.text.trim();
    if (desc.length < 3) {
      setState(() => _error = 'Please enter a description.');
      return;
    }
    Navigator.of(context).pop(desc);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: const Row(children: [
        Icon(Icons.auto_awesome_rounded, color: AppTheme.primary, size: 22),
        SizedBox(width: 8),
        Text(
          'Generate Lesson with AI',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
        ),
      ]),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Describe what you want to teach and AI will build the lesson blocks for you.',
              style: TextStyle(fontSize: 12.5, color: AppTheme.mutedForeground),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _promptCtrl,
              autofocus: true,
              maxLines: 4,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: 'e.g. Present Perfect vs Past Simple...',
                hintStyle: const TextStyle(fontSize: 12.5),
                filled: true,
                fillColor: AppTheme.background,
                errorText: _error,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppTheme.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(color: AppTheme.border),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide:
                      const BorderSide(color: AppTheme.primary, width: 1.5),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submit,
          icon: const Icon(Icons.auto_awesome_rounded, size: 17),
          label: const Text('Generate'),
        ),
      ],
    );
  }
}