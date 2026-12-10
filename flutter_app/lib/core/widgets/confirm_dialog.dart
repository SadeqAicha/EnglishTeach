import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Shows a confirmation dialog and returns true if confirmed, false otherwise.
/// Uses the dialog's own BuildContext to pop — avoids the GoRouter context bug.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Delete',
  String cancelLabel = 'Cancel',
  Color confirmColor = Colors.red,
  IconData? confirmIcon,
}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Text(title,
          style: const TextStyle(fontWeight: FontWeight.bold,
              color: AppTheme.primaryDark)),
      content: Text(message,
          style: const TextStyle(color: AppTheme.mutedForeground, height: 1.4)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: confirmColor),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: confirmIcon != null
              ? Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(confirmIcon, size: 16),
                  const SizedBox(width: 6),
                  Text(confirmLabel),
                ])
              : Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
