import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../theme/app_theme.dart';

/// Displays the target audience chip ("All", a single clickable class, or
/// "N classes" opening a bottom sheet of target classes), matching LessonViewScreen.
class AudienceViewChip extends StatelessWidget {
  final List<dynamic> audienceIds;
  final String audienceLabel;
  final List<Map<String, dynamic>> audienceClasses;
  final bool isTeacher;
  final bool audienceAll;

  const AudienceViewChip({
    super.key,
    required this.audienceIds,
    required this.audienceLabel,
    this.audienceClasses = const [],
    this.isTeacher = false,
    this.audienceAll = false,
  });

  void _showSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _AudienceListSheet(
        classes: audienceClasses,
        isTeacher: isTeacher,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (audienceAll) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.surfaceSuccess,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.groups_rounded, size: 12, color: AppTheme.scoreHigh),
            SizedBox(width: 5),
            Text(
              'All',
              style: TextStyle(
                color: AppTheme.scoreHigh,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    final count = audienceIds.length;
    const color = AppTheme.primary;
    const bg = AppTheme.surfaceAltAccent;

    if (count == 0) return const SizedBox.shrink();

    if (count == 1) {
      return GestureDetector(
        onTap: () {
          final id = audienceIds.first.toString();
          context.push(isTeacher ? '/teacher/classes/$id' : '/student/classes/$id');
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.class_outlined, size: 12, color: color),
              const SizedBox(width: 5),
              Text(
                audienceLabel,
                style: const TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.open_in_new_rounded, size: 10, color: color),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () => _showSheet(context),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.class_outlined, size: 12, color: color),
            const SizedBox(width: 5),
            Text(
              '$count classes',
              style: const TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 4),
            const Icon(Icons.expand_more_rounded, size: 14, color: color),
          ],
        ),
      ),
    );
  }
}

class _AudienceListSheet extends StatelessWidget {
  final List<Map<String, dynamic>> classes;
  final bool isTeacher;

  const _AudienceListSheet({required this.classes, required this.isTeacher});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        14,
        20,
        MediaQuery.of(context).padding.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.shade300,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Row(
            children: [
              Icon(Icons.class_rounded, color: AppTheme.primary, size: 18),
              SizedBox(width: 8),
              Text(
                'Target classes',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.primaryDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final c in classes)
            InkWell(
              onTap: () {
                Navigator.pop(context);
                final id = c['id'].toString();
                context.push(isTeacher ? '/teacher/classes/$id' : '/student/classes/$id');
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceAlt,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppTheme.surfaceAltAccent,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.class_rounded, color: AppTheme.primary, size: 16),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        c['name'] as String? ?? '',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryDark,
                        ),
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, size: 13, color: AppTheme.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
