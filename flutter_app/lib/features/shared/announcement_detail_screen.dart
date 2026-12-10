import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/auth/auth_state.dart';
import '../../core/theme/app_theme.dart';
import '../../core/cache/app_cache.dart';
import '../../core/utils/date_format.dart';
import '../../core/widgets/announcement_poll.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/audience_chip.dart';
import '../../core/widgets/comments_section.dart';
import '../../core/widgets/lesson_media.dart';
import '../teacher/announcement_sheet.dart';

class AnnouncementDetailScreen extends ConsumerStatefulWidget {
  final String announcementId;

  const AnnouncementDetailScreen({super.key, required this.announcementId});

  @override
  ConsumerState<AnnouncementDetailScreen> createState() =>
      _AnnouncementDetailScreenState();
}

class _AnnouncementDetailScreenState
    extends ConsumerState<AnnouncementDetailScreen> {
  Map<String, dynamic>? _announcement;
  List<dynamic> _classes = [];
  bool _loading = true;
  String? _error;

  String get _cacheKey => 'announcement_detail_${widget.announcementId}';

  @override
  void initState() {
    super.initState();
    final cached = AppCache.get<Map<String, dynamic>>(_cacheKey);
    if (cached != null) {
      _announcement = cached['announcement'] as Map<String, dynamic>?;
      _classes = cached['classes'] as List<dynamic>? ?? [];
      _loading = false;
      _load(silent: true);
    } else {
      _load();
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && _announcement == null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final dio = ref.read(dioProvider);
      final isTeacher = ref.read(authStateProvider).user?.isTeacher ?? false;
      final futures = await Future.wait([
        dio.get('/announcements/${widget.announcementId}/'),
        if (isTeacher) dio.get('/classes/'),
      ]);
      final ann = Map<String, dynamic>.from(futures[0].data as Map);
      final classes = (isTeacher && futures.length > 1)
          ? futures[1].data as List<dynamic>
          : _classes;
      AppCache.set(_cacheKey, {
        'announcement': ann,
        'classes': classes,
      });
      if (!mounted) return;
      setState(() {
        _announcement = ann;
        _classes = classes;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_announcement == null) _error = 'Unable to load announcement.';
      });
    }
  }

  Future<void> _publish() async {
    try {
      await ref.read(dioProvider).patch(
        '/announcements/${widget.announcementId}/',
        data: {'published': true},
      );
      triggerContentRefresh(ref);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Announcement published!'),
            backgroundColor: AppTheme.accentAnnounce,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _edit() async {
    if (_announcement == null) return;
    await showAnnouncementSheet(
      context,
      classes: _classes,
      existingAnnouncement: _announcement,
      onPosted: () {
        triggerContentRefresh(ref);
        _load();
      },
    );
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete announcement?'),
        content: const Text('This action cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.destructive),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await ref.read(dioProvider).delete('/announcements/${widget.announcementId}/');
      triggerContentRefresh(ref);
      if (mounted) context.pop(true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Delete failed: $e'),
            backgroundColor: AppTheme.destructive,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null || _announcement == null) {
      return Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(title: const Text('Announcement')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.red, size: 48),
              const SizedBox(height: 12),
              Text(_error ?? 'Not found', style: const TextStyle(color: Colors.red)),
              const SizedBox(height: 16),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }

    final ann = _announcement!;
    final isTeacher = ref.watch(authStateProvider).user?.isTeacher ?? false;
    final title = ann['title'] as String? ?? '';
    final body = ann['body'] as String? ?? '';
    final published = ann['published'] as bool? ?? true;
    final dateStr = postDate(
      (published ? ann['published_at'] : ann['created_at']) as String?,
    );
    final attachment = ann['attachment'] is Map
        ? Map<String, dynamic>.from(ann['attachment'] as Map)
        : null;
    final poll = ann['poll'] is Map
        ? Map<String, dynamic>.from(ann['poll'] as Map)
        : null;
    final topPad = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    AppTheme.accentAnnounce,
                    AppTheme.accentAnnounce.withAlpha(210),
                  ],
                ),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
                boxShadow: AppTheme.elevatedShadow,
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(28),
                ),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: HeaderPatternPainter(),
                        child: const SizedBox.expand(),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, topPad + 12, 16, 24),
                      child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () => context.pop(),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(35),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.arrow_back_ios_new_rounded,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(35),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.campaign_rounded,
                                size: 14, color: Colors.white),
                            SizedBox(width: 5),
                            Text(
                              'Announcement',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!published) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 4),
                          decoration: BoxDecoration(
                            color: const Color(0xFF64748B),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: const Text(
                            'Draft',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                      const Spacer(),
                      if (isTeacher) ...[
                        if (!published)
                          TextButton.icon(
                            onPressed: _publish,
                            icon: const Icon(Icons.publish_rounded,
                                size: 16, color: Colors.white),
                            label: const Text(
                              'Publish',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                            style: TextButton.styleFrom(
                              backgroundColor: Colors.white.withAlpha(35),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                          ),
                        PopupMenuButton<String>(
                          icon: const Icon(Icons.more_horiz_rounded,
                              color: Colors.white),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'edit',
                              child: Row(children: [
                                Icon(Icons.edit_outlined, size: 17),
                                SizedBox(width: 8),
                                Text('Edit'),
                              ]),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(children: [
                                Icon(Icons.delete_outline_rounded,
                                    size: 17, color: AppTheme.destructive),
                                SizedBox(width: 8),
                                Text('Delete',
                                    style:
                                        TextStyle(color: AppTheme.destructive)),
                              ]),
                            ),
                          ],
                          onSelected: (v) {
                            if (v == 'edit') _edit();
                            if (v == 'delete') _delete();
                          },
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    title.isNotEmpty ? title : 'Announcement',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Audience & date bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          published
                              ? Icons.check_circle_outline_rounded
                              : Icons.schedule_rounded,
                          size: 15,
                          color: published
                              ? AppTheme.accentDialogue
                              : AppTheme.accentSpelling,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          dateStr.isNotEmpty ? dateStr : 'Just now',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: published
                                ? AppTheme.scoreHigh
                                : AppTheme.warningForeground,
                          ),
                        ),
                        if (isTeacher) ...[
                          const Spacer(),
                          AudienceViewChip(
                            audienceIds: (ann['audience_ids'] as List?) ??
                                (ann['audience'] as List?) ??
                                const [],
                            audienceLabel:
                                (ann['audience_label'] as String? ?? '')
                                        .isNotEmpty
                                    ? ann['audience_label'] as String
                                    : (ann['class_name'] as String? ?? 'All'),
                            audienceClasses:
                                ((ann['audience_classes'] as List?) ?? const [])
                                    .map((e) =>
                                        Map<String, dynamic>.from(e as Map))
                                    .toList(),
                            isTeacher: true,
                            audienceAll: ann['audience_all'] as bool? ?? false,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  // Body + single attachment at the end
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: AppTheme.softShadow,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          body,
                          style: const TextStyle(
                            fontSize: 15,
                            color: AppTheme.primaryDark,
                            height: 1.65,
                          ),
                        ),
                        if (poll != null) ...[
                          const SizedBox(height: 18),
                          AnnouncementPollCard(
                            announcementId: widget.announcementId,
                            poll: poll,
                            onVoted: (updatedPoll) {
                              setState(() {
                                _announcement = {
                                  ...?_announcement,
                                  'poll': updatedPoll,
                                };
                              });
                              triggerContentRefresh(ref);
                            },
                          ),
                        ],
                        if (attachment != null) ...[
                          const SizedBox(height: 18),
                          const Divider(height: 1),
                          const SizedBox(height: 16),
                          AttachmentPreviewCard(attachment: attachment),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  CommentsSection(
                    targetType: 'announcement',
                    targetId: widget.announcementId,
                    accentColor: AppTheme.accentAnnounce,
                    margin: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
