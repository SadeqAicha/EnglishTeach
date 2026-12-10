import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';
import '../utils/date_format.dart';
import 'announcement_poll.dart';
import 'article_card.dart';
import 'audience_chip.dart';
import 'lesson_media.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Shared Lesson Card
// ─────────────────────────────────────────────────────────────────────────────

class ContentLessonCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isTeacher;
  final VoidCallback? onView;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ContentLessonCard({
    super.key,
    required this.item,
    required this.isTeacher,
    this.onView,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final published = item['published'] as bool? ?? false;
    final title = item['title'] as String? ?? 'Untitled';
    final desc = item['description'] as String? ?? '';
    final audienceLabel = (item['audience_label'] as String? ?? '').isNotEmpty
        ? item['audience_label'] as String
        : (item['class_name'] as String? ?? '');
    final coverImage = item['cover_image'] as String?;
    final dateStr = postDate(
      published
          ? item['published_at'] as String?
          : (item['updated_at'] as String? ?? item['created_at'] as String?),
    );

    return ArticleCard(
      onTap: onView,
      coverImageUrl: coverImage,
      coverGradient: !published ? CoverGradients.expired : CoverGradients.lesson,
      fallbackIcon: Icons.menu_book_rounded,
      coverTopLeft: published
          ? null
          : const CoverBadge(
              label: 'Draft',
              icon: Icons.edit_note_rounded,
              backgroundColor: Color(0xFF64748B),
              textColor: Colors.white,
            ),
      coverTopRight: isTeacher
          ? CardMenuPill(onEdit: onEdit, onDelete: onDelete)
          : null,
      eyebrow: isTeacher
          ? (audienceLabel.isEmpty ? 'All Classes' : audienceLabel)
          : 'Lesson',
      eyebrowIcon: Icons.groups_outlined,
      eyebrowColor: AppTheme.primary,
      title: title,
      description: desc,
      footerLeft: Row(children: [
        const Icon(Icons.schedule_rounded,
            size: 13, color: AppTheme.mutedForeground),
        const SizedBox(width: 4),
        Text(
          dateStr,
          style:
              const TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
        ),
      ]),
      footerRight: const Icon(
        Icons.arrow_forward_rounded,
        size: 18,
        color: AppTheme.primary,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared Quiz Card
// ─────────────────────────────────────────────────────────────────────────────

class ContentQuizCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isTeacher;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ContentQuizCard({
    super.key,
    required this.item,
    required this.isTeacher,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  String get _deadlineLabel {
    final deadline = item['deadline'] as String?;
    if (deadline == null || deadline.isEmpty) return '';
    try {
      final dt = DateTime.parse(deadline).toLocal();
      final now = DateTime.now();
      if (dt.isBefore(now)) return 'Expired';
      final diff = dt.difference(now);
      if (diff.inHours < 24) return 'In ${diff.inHours}h';
      if (diff.inDays == 1) return 'Tomorrow';
      if (diff.inDays < 7) return 'In ${diff.inDays} days';
      return '${dt.day}/${dt.month}/${dt.year}';
    } catch (_) {
      return '';
    }
  }

  bool get _isExpired {
    final deadline = item['deadline'] as String?;
    if (deadline == null || deadline.isEmpty) return false;
    try {
      return DateTime.parse(deadline).toLocal().isBefore(DateTime.now());
    } catch (_) {
      return false;
    }
  }

  bool get _isPublished => item['published_at'] != null;

  @override
  Widget build(BuildContext context) {
    final title = item['title'] as String? ?? 'Quiz';
    final description = item['description'] as String? ?? '';
    final qType = item['question_type'] as String? ?? '';
    final className = item['class_name'] as String? ?? '';
    final coverImage = item['cover_image'] as String?;
    final timeLimitSeconds = item['time_limit_seconds'] as int?;
    final mySub = item['my_submission'] is Map
        ? Map<String, dynamic>.from(item['my_submission'] as Map)
        : null;
    final isDone = !isTeacher && mySub != null;
    final myScore = (mySub?['score'] as num?)?.toDouble();

    final String qTypeLabel;
    switch (qType) {
      case 'multiple_choice':
        qTypeLabel = 'MCQ';
      case 'true_false':
        qTypeLabel = 'True / False';
      case 'fill_in_the_blank':
        qTypeLabel = 'Fill Gaps';
      default:
        qTypeLabel = qType;
    }

    return ArticleCard(
      onTap: onTap,
      coverImageUrl: coverImage,
      coverGradient: (!_isPublished || _isExpired)
          ? CoverGradients.expired
          : CoverGradients.quiz,
      fallbackIcon: Icons.quiz_rounded,
      coverTopLeft: !_isPublished
          ? const CoverBadge(
              label: 'Draft',
              icon: Icons.edit_note_rounded,
              backgroundColor: Color(0xFF64748B),
              textColor: Colors.white,
            )
          : isDone
              ? CoverBadge(
                  label: myScore != null
                      ? 'Done · ${myScore.toStringAsFixed(0)}%'
                      : 'Completed',
                  icon: Icons.check_circle_rounded,
                  backgroundColor: AppTheme.successSoft,
                  textColor: AppTheme.scoreHigh,
                )
              : null,
      coverTopRight: isTeacher && (onEdit != null || onDelete != null)
          ? CardMenuPill(onEdit: onEdit, onDelete: onDelete)
          : null,
      eyebrow: isTeacher
          ? (className.isEmpty ? 'All Classes' : className)
          : 'Quiz',
      eyebrowIcon: Icons.class_outlined,
      eyebrowColor: AppTheme.accentQuiz,
      title: title,
      description: description,
      tags: [
        if (qTypeLabel.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: AppTheme.surfaceAltAccent,
              borderRadius: BorderRadius.circular(50),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.checklist_rounded,
                  size: 11, color: AppTheme.accentQuiz),
              const SizedBox(width: 4),
              Text(
                qTypeLabel,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.accentQuiz,
                ),
              ),
            ]),
          ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color:
                timeLimitSeconds != null ? AppTheme.warningBg : AppTheme.secondary,
            borderRadius: BorderRadius.circular(50),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(
              Icons.timer_outlined,
              size: 11,
              color: timeLimitSeconds != null
                  ? AppTheme.warningForeground
                  : AppTheme.mutedForeground,
            ),
            const SizedBox(width: 3),
            Text(
              timeLimitSeconds != null ? '${timeLimitSeconds}s / Q' : 'No limit',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: timeLimitSeconds != null
                    ? AppTheme.warningForeground
                    : AppTheme.mutedForeground,
              ),
            ),
          ]),
        ),
      ],
      footerLeft: _deadlineLabel.isNotEmpty
          ? Row(children: [
              Icon(
                Icons.event_outlined,
                size: 13,
                color:
                    _isExpired ? AppTheme.destructive : AppTheme.mutedForeground,
              ),
              const SizedBox(width: 4),
              Text(
                _deadlineLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: _isExpired
                      ? AppTheme.destructive
                      : AppTheme.mutedForeground,
                ),
              ),
            ])
          : const Text(
              'Tap to open quiz',
              style: TextStyle(fontSize: 11, color: AppTheme.mutedForeground),
            ),
      footerRight: const Icon(
        Icons.arrow_forward_rounded,
        size: 18,
        color: AppTheme.accentQuiz,
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared Announcement Card
// ─────────────────────────────────────────────────────────────────────────────

class ContentAnnouncementCard extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isTeacher;
  final VoidCallback? onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ContentAnnouncementCard({
    super.key,
    required this.item,
    required this.isTeacher,
    this.onTap,
    this.onEdit,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final title = item['title'] as String? ?? '';
    final body = item['body'] as String? ?? '';
    final className = item['class_name'] as String? ?? '';
    final published = item['published'] as bool? ?? false;
    final dateStr = postDate(
      published
          ? item['published_at'] as String?
          : (item['updated_at'] as String? ?? item['created_at'] as String?),
    );

    return GestureDetector(
      onTap: onTap ?? () => context.push('/announcements/${item['id']}'),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: AppTheme.softShadow,
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 4,
                  decoration: BoxDecoration(
                    color: published
                        ? AppTheme.accentAnnounce
                        : const Color(0xFF64748B),
                    borderRadius: const BorderRadius.only(
                      topLeft: Radius.circular(16),
                      bottomLeft: Radius.circular(16),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Container(
                            width: 32,
                            height: 32,
                            decoration: BoxDecoration(
                              color: AppTheme.accentAnnounce.withAlpha(20),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.campaign_rounded,
                                color: AppTheme.accentAnnounce, size: 16),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: isTeacher
                                ? Align(
                                    alignment: Alignment.centerLeft,
                                    child: AudienceViewChip(
                                      audienceIds: (item['audience_ids']
                                              as List?) ??
                                          (item['audience'] as List?) ??
                                          const [],
                                      audienceLabel: (item['audience_label']
                                                  as String? ??
                                              '')
                                              .isNotEmpty
                                          ? item['audience_label'] as String
                                          : (className.isEmpty
                                              ? 'All'
                                              : className),
                                      audienceClasses:
                                          ((item['audience_classes']
                                                      as List?) ??
                                                  const [])
                                              .map((e) =>
                                                  Map<String, dynamic>.from(
                                                      e as Map))
                                              .toList(),
                                      isTeacher: true,
                                      audienceAll:
                                          item['audience_all'] as bool? ??
                                              false,
                                    ),
                                  )
                                : const Text(
                                    'Announcement',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: AppTheme.mutedForeground),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                          if (!published) ...[
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF64748B),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Draft',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                          ],
                          if (dateStr.isNotEmpty)
                            Text(dateStr,
                                style: const TextStyle(
                                    fontSize: 11,
                                    color: AppTheme.mutedForeground)),
                          if (isTeacher && (onEdit != null || onDelete != null))
                            SizedBox(
                              width: 28,
                              height: 28,
                              child: PopupMenuButton<String>(
                                icon: const Icon(Icons.more_horiz_rounded,
                                    size: 18, color: AppTheme.mutedForeground),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 28, minHeight: 28),
                                itemBuilder: (_) => [
                                  if (onEdit != null)
                                    const PopupMenuItem(
                                        value: 'edit',
                                        child: Row(children: [
                                          Icon(Icons.edit_outlined,
                                              size: 16,
                                              color: AppTheme.primaryDark),
                                          SizedBox(width: 8),
                                          Text('Edit'),
                                        ])),
                                  if (onDelete != null)
                                    const PopupMenuItem(
                                        value: 'delete',
                                        child: Row(children: [
                                          Icon(Icons.delete_outline_rounded,
                                              size: 16, color: Colors.red),
                                          SizedBox(width: 8),
                                          Text('Delete',
                                              style:
                                                  TextStyle(color: Colors.red)),
                                        ])),
                                ],
                                onSelected: (v) {
                                  if (v == 'edit') onEdit?.call();
                                  if (v == 'delete') onDelete?.call();
                                },
                              ),
                            ),
                        ]),
                        const SizedBox(height: 10),
                        if (title.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(title,
                                style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primaryDark,
                                    height: 1.3),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ),
                        if (body.isNotEmpty)
                          Text(body,
                              style: const TextStyle(
                                  fontSize: 13,
                                  color: AppTheme.mutedForeground,
                                  height: 1.5),
                              maxLines: title.isNotEmpty ? 2 : 3,
                              overflow: TextOverflow.ellipsis),
                        if (item['poll'] is Map) ...[
                          const SizedBox(height: 10),
                          AnnouncementPollCard(
                            announcementId: item['id'].toString(),
                            poll: Map<String, dynamic>.from(
                                item['poll'] as Map),
                            compact: true,
                          ),
                        ],
                        if (item['attachment'] is Map) ...[
                          const SizedBox(height: 10),
                          AttachmentPreviewCard(
                            attachment: Map<String, dynamic>.from(
                                item['attachment'] as Map),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
