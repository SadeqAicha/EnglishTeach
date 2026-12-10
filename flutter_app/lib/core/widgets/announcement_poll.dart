import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/api_client.dart';
import '../theme/app_theme.dart';

/// Interactive poll card rendered inside an announcement (detail screen & cards).
class AnnouncementPollCard extends ConsumerStatefulWidget {
  final String announcementId;
  final Map<String, dynamic> poll;
  final bool compact;
  final ValueChanged<Map<String, dynamic>>? onVoted;

  const AnnouncementPollCard({
    super.key,
    required this.announcementId,
    required this.poll,
    this.compact = false,
    this.onVoted,
  });

  @override
  ConsumerState<AnnouncementPollCard> createState() =>
      _AnnouncementPollCardState();
}

class _AnnouncementPollCardState extends ConsumerState<AnnouncementPollCard> {
  late Map<String, dynamic> _poll;
  bool _voting = false;

  @override
  void initState() {
    super.initState();
    _poll = Map<String, dynamic>.from(widget.poll);
  }

  @override
  void didUpdateWidget(covariant AnnouncementPollCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.poll != oldWidget.poll) {
      _poll = Map<String, dynamic>.from(widget.poll);
    }
  }

  Future<void> _vote(String optionId) async {
    if (_voting) return;
    setState(() => _voting = true);
    try {
      final resp = await ref.read(dioProvider).post(
        '/announcements/${widget.announcementId}/poll/vote/',
        data: {'option_id': optionId},
      );
      final updated = Map<String, dynamic>.from(resp.data as Map);
      if (mounted) {
        setState(() => _poll = updated);
        widget.onVoted?.call(updated);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not submit vote. Please try again.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _voting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final question = _poll['question'] as String? ?? '';
    final allowMultiple = _poll['allow_multiple'] as bool? ?? false;
    final totalVotes = _poll['total_votes'] as int? ?? 0;
    final votedIds = ((_poll['user_voted_option_ids'] as List<dynamic>?) ?? [])
        .map((e) => e.toString())
        .toSet();
    final options = ((_poll['options'] as List<dynamic>?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    if (question.isEmpty || options.isEmpty) return const SizedBox.shrink();

    final hasVoted = votedIds.isNotEmpty;

    return Container(
      padding: EdgeInsets.all(widget.compact ? 12 : 14),
      decoration: BoxDecoration(
        color: AppTheme.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const Icon(Icons.poll_rounded,
                size: 16, color: AppTheme.accentAnnounce),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                question,
                style: TextStyle(
                  fontSize: widget.compact ? 13.5 : 14.5,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark,
                ),
              ),
            ),
            if (allowMultiple)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primary.withAlpha(20),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Multi',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 10),
          ...options.map((opt) {
            final optId = opt['id']?.toString() ?? '';
            final text = opt['text'] as String? ?? '';
            final pct = opt['percentage'] as int? ?? 0;
            final count = opt['votes_count'] as int? ?? 0;
            final isSelected = votedIds.contains(optId);

            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: GestureDetector(
                onTap: _voting ? null : () => _vote(optId),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isSelected
                          ? AppTheme.accentAnnounce
                          : AppTheme.border,
                      width: isSelected ? 1.5 : 1,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: Stack(
                      children: [
                        if (hasVoted && pct > 0)
                          Positioned.fill(
                            child: FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: (pct / 100).clamp(0.0, 1.0),
                              child: Container(
                                color: isSelected
                                    ? AppTheme.accentAnnounce.withAlpha(32)
                                    : AppTheme.primary.withAlpha(16),
                              ),
                            ),
                          ),
                        Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: widget.compact ? 9 : 11,
                          ),
                          child: Row(children: [
                            Icon(
                              isSelected
                                  ? (allowMultiple
                                      ? Icons.check_box_rounded
                                      : Icons.check_circle_rounded)
                                  : (allowMultiple
                                      ? Icons.check_box_outline_blank_rounded
                                      : Icons.radio_button_unchecked_rounded),
                              size: 17,
                              color: isSelected
                                  ? AppTheme.accentAnnounce
                                  : AppTheme.mutedForeground,
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                text,
                                style: TextStyle(
                                  fontSize: widget.compact ? 13 : 13.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: AppTheme.primaryDark,
                                ),
                              ),
                            ),
                            if (hasVoted) ...[
                              const SizedBox(width: 8),
                              Text(
                                '$pct% ($count)',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: isSelected
                                      ? AppTheme.accentAnnounce
                                      : AppTheme.mutedForeground,
                                ),
                              ),
                            ],
                          ]),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),
          Row(children: [
            Text(
              '$totalVotes vote${totalVotes != 1 ? 's' : ''}',
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.mutedForeground,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (_voting) ...[
              const SizedBox(width: 8),
              const SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(strokeWidth: 1.5),
              ),
            ],
          ]),
        ],
      ),
    );
  }
}
