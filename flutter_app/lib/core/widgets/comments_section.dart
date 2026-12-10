import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/api_client.dart';
import '../auth/auth_state.dart';
import '../cache/app_cache.dart';
import '../theme/app_theme.dart';

/// Complete, threaded comments section for Lessons, Announcements, and Quizzes.
///
/// Supports:
/// - Stale-while-revalidate caching via [AppCache]
/// - Posting comments & 1-level threaded replies
/// - Inline editing (author only) & deleting (author or content teacher)
/// - Teacher badge & relative timestamps
class CommentsSection extends ConsumerStatefulWidget {
  final String targetType; // 'lesson' | 'announcement' | 'quiz'
  final String targetId;
  final Color accentColor;
  final EdgeInsetsGeometry margin;

  const CommentsSection({
    super.key,
    required this.targetType,
    required this.targetId,
    this.accentColor = AppTheme.primary,
    this.margin = const EdgeInsets.fromLTRB(16, 14, 16, 0),
  });

  @override
  ConsumerState<CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends ConsumerState<CommentsSection> {
  final _inputCtrl = TextEditingController();
  final _inputFocus = FocusNode();
  List<Map<String, dynamic>> _comments = [];
  bool _loading = true;
  bool _posting = false;
  Map<String, dynamic>? _replyingTo;

  String get _cacheKey => 'comments_${widget.targetType}_${widget.targetId}';

  @override
  void initState() {
    super.initState();
    final cached = AppCache.get<List<Map<String, dynamic>>>(_cacheKey);
    if (cached != null) {
      _comments = cached;
      _loading = false;
      _load(silent: true);
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  int get _totalCount {
    int total = _comments.length;
    for (final c in _comments) {
      final replies = c['replies'] as List<dynamic>? ?? const [];
      total += replies.length;
    }
    return total;
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _comments.isEmpty) {
      setState(() => _loading = true);
    }
    try {
      final resp = await ref.read(dioProvider).get(
        '/comments/',
        queryParameters: {
          'target_type': widget.targetType,
          'target_id': widget.targetId,
        },
      );
      final list = (resp.data as List<dynamic>)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      AppCache.set(_cacheKey, list);
      if (!mounted) return;
      setState(() {
        _comments = list;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    final text = _inputCtrl.text.trim();
    if (text.isEmpty || _posting) return;
    setState(() => _posting = true);
    try {
      await ref.read(dioProvider).post('/comments/', data: {
        'target_type': widget.targetType,
        'target_id': widget.targetId,
        'body': text,
        if (_replyingTo != null) 'parent_id': _replyingTo!['id'],
      });
      _inputCtrl.clear();
      _replyingTo = null;
      _inputFocus.unfocus();
      await _load(silent: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not post comment. Please try again.'),
            backgroundColor: AppTheme.destructive,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  Future<void> _editComment(Map<String, dynamic> comment) async {
    final updated = await showDialog<String>(
      context: context,
      builder: (_) => _EditCommentDialog(
        initialBody: comment['body'] as String? ?? '',
      ),
    );
    if (updated == null) return;
    try {
      await ref.read(dioProvider).patch(
        '/comments/${comment['id']}/',
        data: {'body': updated},
      );
      await _load(silent: true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update comment.'),
            backgroundColor: AppTheme.destructive,
          ),
        );
      }
    }
  }

  Future<void> _deleteComment(Map<String, dynamic> comment) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Comment?'),
        content: const Text('This comment cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      await ref.read(dioProvider).delete('/comments/${comment['id']}/');
      await _load(silent: true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(authStateProvider).user;
    final myInitials = _initials(me?.displayName ?? 'U');

    return Container(
      margin: widget.margin,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppTheme.border.withAlpha(140)),
        boxShadow: AppTheme.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── Header ────────────────────────────────────────────────────────
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: widget.accentColor.withAlpha(22),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 18,
                  color: widget.accentColor,
                ),
              ),
              const SizedBox(width: 10),
              const Text(
                'Comments',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Text(
                  '$_totalCount',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // ── Replying banner ───────────────────────────────────────────────
          if (_replyingTo != null)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: BoxDecoration(
                color: widget.accentColor.withAlpha(16),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: widget.accentColor.withAlpha(55)),
              ),
              child: Row(
                children: [
                  Icon(Icons.reply_rounded, size: 15, color: widget.accentColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Replying to ${_replyingTo!['author_name'] ?? 'comment'}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: widget.accentColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  GestureDetector(
                    onTap: () => setState(() => _replyingTo = null),
                    child: Icon(Icons.close_rounded,
                        size: 16, color: widget.accentColor),
                  ),
                ],
              ),
            ),

          // ── Composer ──────────────────────────────────────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: widget.accentColor.withAlpha(28),
                child: Text(
                  myInitials,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: widget.accentColor,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _inputCtrl,
                  focusNode: _inputFocus,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    hintText: _replyingTo != null
                        ? 'Write a reply...'
                        : 'Write a comment...',
                    hintStyle: const TextStyle(
                        fontSize: 13.5, color: AppTheme.mutedForeground),
                    filled: true,
                    fillColor: AppTheme.surface,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: AppTheme.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide:
                          BorderSide(color: widget.accentColor, width: 1.5),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _posting ? null : _submit,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: widget.accentColor,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: _posting
                      ? const Padding(
                          padding: EdgeInsets.all(11),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(
                          Icons.send_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // ── Comments list ─────────────────────────────────────────────────
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_comments.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Column(
                children: [
                  Icon(Icons.forum_outlined,
                      size: 28, color: AppTheme.mutedForeground),
                  SizedBox(height: 6),
                  Text(
                    'No comments yet',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryDark,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Be the first to ask a question or share a thought!',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 12, color: AppTheme.mutedForeground),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _comments.length,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (_, i) {
                final c = _comments[i];
                final replies = (c['replies'] as List<dynamic>? ?? const [])
                    .map((r) => Map<String, dynamic>.from(r as Map))
                    .toList();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _CommentTile(
                      comment: c,
                      accentColor: widget.accentColor,
                      onReply: () {
                        setState(() => _replyingTo = c);
                        _inputFocus.requestFocus();
                      },
                      onEdit: () => _editComment(c),
                      onDelete: () => _deleteComment(c),
                    ),
                    if (replies.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 20, top: 8),
                        child: Container(
                          padding: const EdgeInsets.only(left: 12),
                          decoration: const BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                  color: AppTheme.border, width: 2),
                            ),
                          ),
                          child: Column(
                            children: replies
                                .map((r) => Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: _CommentTile(
                                        comment: r,
                                        accentColor: widget.accentColor,
                                        isReply: true,
                                        onEdit: () => _editComment(r),
                                        onDelete: () => _deleteComment(r),
                                      ),
                                    ))
                                .toList(),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  final Map<String, dynamic> comment;
  final Color accentColor;
  final bool isReply;
  final VoidCallback? onReply;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _CommentTile({
    required this.comment,
    required this.accentColor,
    this.isReply = false,
    this.onReply,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final name = comment['author_name'] as String? ?? 'User';
    final isTeacher = comment['author_role'] == 'Teacher';
    final body = comment['body'] as String? ?? '';
    final isMine = comment['is_mine'] == true;
    final canDelete = comment['can_delete'] == true;
    final isEdited = comment['is_edited'] == true;
    final timeStr = _relativeTime(comment['created_at'] as String?);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isReply ? AppTheme.surface : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border.withAlpha(110)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: isReply ? 13 : 15,
                backgroundColor: isTeacher
                    ? AppTheme.primary.withAlpha(28)
                    : const Color(0xFFE2E8F0),
                child: Text(
                  _initials(name),
                  style: TextStyle(
                    fontSize: isReply ? 10 : 11,
                    fontWeight: FontWeight.bold,
                    color: isTeacher ? AppTheme.primary : AppTheme.primaryDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryDark,
                      ),
                    ),
                    if (isTeacher)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withAlpha(20),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text(
                          'Teacher',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primary,
                          ),
                        ),
                      ),
                    Text(
                      isEdited ? '$timeStr • edited' : timeStr,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppTheme.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              if (isMine || canDelete)
                PopupMenuButton<String>(
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_horiz_rounded,
                      size: 18, color: AppTheme.mutedForeground),
                  onSelected: (val) {
                    if (val == 'edit') onEdit();
                    if (val == 'delete') onDelete();
                  },
                  itemBuilder: (_) => [
                    if (isMine)
                      const PopupMenuItem(
                        value: 'edit',
                        child: Row(children: [
                          Icon(Icons.edit_outlined, size: 17),
                          SizedBox(width: 8),
                          Text('Edit'),
                        ]),
                      ),
                    if (canDelete)
                      const PopupMenuItem(
                        value: 'delete',
                        child: Row(children: [
                          Icon(Icons.delete_outline_rounded,
                              size: 17, color: Colors.red),
                          SizedBox(width: 8),
                          Text('Delete', style: TextStyle(color: Colors.red)),
                        ]),
                      ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              fontSize: 13.5,
              color: AppTheme.primaryDark,
              height: 1.4,
            ),
          ),
          if (!isReply && onReply != null) ...[
            const SizedBox(height: 6),
            GestureDetector(
              onTap: onReply,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.reply_rounded, size: 14, color: accentColor),
                  const SizedBox(width: 4),
                  Text(
                    'Reply',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: accentColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+'));
  if (parts.isEmpty || parts.first.isEmpty) return '?';
  if (parts.length >= 2) {
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }
  return parts.first[0].toUpperCase();
}

String _relativeTime(String? iso) {
  if (iso == null || iso.isEmpty) return '';
  try {
    final dt = DateTime.parse(iso).toLocal();
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${months[dt.month - 1]} ${dt.day}';
  } catch (_) {
    return '';
  }
}

class _EditCommentDialog extends StatefulWidget {
  final String initialBody;
  const _EditCommentDialog({required this.initialBody});

  @override
  State<_EditCommentDialog> createState() => _EditCommentDialogState();
}

class _EditCommentDialogState extends State<_EditCommentDialog> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.initialBody);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit Comment'),
      content: TextField(
        controller: _ctrl,
        maxLines: 4,
        minLines: 2,
        autofocus: true,
        decoration: const InputDecoration(
          hintText: 'Update your comment...',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            final v = _ctrl.text.trim();
            if (v.isNotEmpty) Navigator.of(context).pop(v);
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
