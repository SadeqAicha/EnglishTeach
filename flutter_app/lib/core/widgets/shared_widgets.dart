import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

// ══════════════════════════════════════════════════════════════════════════════
// SHARED WIDGETS - Reusable components across the app
// ══════════════════════════════════════════════════════════════════════════════

/// Empty state widget with icon, message and hint
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final String hint;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    required this.hint,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 64, color: AppTheme.emptyIcon),
          const SizedBox(height: 16),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.mutedForeground)),
          const SizedBox(height: 8),
          Text(hint,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey)),
          if (action != null) ...[
            const SizedBox(height: 20),
            action!,
          ],
        ]),
      ),
    );
  }
}

/// Badge widget for status indicators
class Badge extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const Badge({
    super.key,
    required this.label,
    required this.color,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(20),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
        ],
        Text(label,
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      ]),
    );
  }
}

/// Chip widget for simple badges
class Chip extends StatelessWidget {
  final String label;
  final EdgeInsets padding;

  const Chip({
    super.key,
    required this.label,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: AppTheme.primaryDark.withAlpha(15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label,
          style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: AppTheme.primaryDark)),
    );
  }
}

/// Action button widget for bottom action bars
class ActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const ActionBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                  color: color.withAlpha(60),
                  blurRadius: 10,
                  offset: const Offset(0, 4))
            ],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: Colors.white, size: 24),
            const SizedBox(height: 4),
            Text(label,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

/// Quiz/Content expiration badge
class ExpirationBadge extends StatelessWidget {
  final DateTime? deadline;
  final bool published;

  const ExpirationBadge({
    super.key,
    this.deadline,
    this.published = true,
  });

  bool get isExpired {
    if (deadline == null) return false;
    return DateTime.now().isAfter(deadline!);
  }

  bool get isExpiringSoon {
    if (deadline == null) return false;
    final now = DateTime.now();
    final hoursUntil = deadline!.difference(now).inHours;
    return hoursUntil > 0 && hoursUntil <= 24;
  }

  @override
  Widget build(BuildContext context) {
    if (!published) {
      return const Badge(
        label: 'Draft',
        color: AppTheme.accentSpelling,
        icon: Icons.pending_rounded,
      );
    }

    if (isExpired) {
      return const Badge(
        label: 'Expired',
        color: Colors.red,
        icon: Icons.block_rounded,
      );
    }

    if (isExpiringSoon) {
      return Badge(
        label: 'Due Soon',
        color: AppTheme.accentSpelling,
        icon: Icons.access_alarm_rounded,
      );
    }

    return const Badge(
      label: 'Active',
      color: AppTheme.accentQuiz,
      icon: Icons.check_circle_rounded,
    );
  }
}

/// Deadline indicator with formatted time
class DeadlineIndicator extends StatelessWidget {
  final DateTime? deadline;
  final bool showIcon;

  const DeadlineIndicator({
    super.key,
    required this.deadline,
    this.showIcon = true,
  });

  String _formatDeadline(DateTime dt) {
    final now = DateTime.now();
    final diff = dt.difference(now);

    if (diff.isNegative) return 'Expired';
    if (diff.inDays > 7) {
      final months = [
        'Jan',
        'Feb',
        'Mar',
        'Apr',
        'May',
        'Jun',
        'Jul',
        'Aug',
        'Sep',
        'Oct',
        'Nov',
        'Dec'
      ];
      return '${months[dt.month - 1]} ${dt.day}';
    }
    if (diff.inDays > 0) return '${diff.inDays}d left';
    if (diff.inHours > 0) return '${diff.inHours}h left';
    return '${diff.inMinutes}m left';
  }

  @override
  Widget build(BuildContext context) {
    if (deadline == null) return const SizedBox.shrink();

    final isExpired = DateTime.now().isAfter(deadline!);
    final color = isExpired ? Colors.red : AppTheme.primaryDark;

    return Row(mainAxisSize: MainAxisSize.min, children: [
      if (showIcon) ...[
        Icon(Icons.access_time_rounded, size: 14, color: color),
        const SizedBox(width: 4),
      ],
      Text(_formatDeadline(deadline!),
          style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w500)),
    ]);
  }
}

/// Confirmation dialog helper
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = 'Confirm',
  String cancelText = 'Cancel',
  bool isDestructive = false,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelText),
        ),
        FilledButton(
          style: isDestructive
              ? FilledButton.styleFrom(backgroundColor: Colors.red)
              : null,
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(confirmText),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Loading overlay widget
class LoadingOverlay extends StatelessWidget {
  final bool isLoading;
  final Widget child;
  final String? message;

  const LoadingOverlay({
    super.key,
    required this.isLoading,
    required this.child,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        if (isLoading)
          Container(
            color: Colors.black54,
            child: Center(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(),
                  if (message != null) ...[
                    const SizedBox(height: 16),
                    Text(message!,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ]),
              ),
            ),
          ),
      ],
    );
  }
}
