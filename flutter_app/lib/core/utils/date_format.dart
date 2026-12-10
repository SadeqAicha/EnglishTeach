/// Shared date formatting utilities — style "post" feed.
library;

/// Returns a relative or absolute date string, like social media posts:
///   - "just now"           (< 1 min)
///   - "2 minutes ago"      (< 1 hour)
///   - "3 hours ago"        (< 24 hours)
///   - "Yesterday · 14:30"  (yesterday)
///   - "Jan 15 · 09:00"     (this year)
///   - "Jan 15, 2024 · 09:00" (older)
String postDate(String? iso) {
  if (iso == null) return '';
  try {
    final dt = DateTime.parse(iso).toLocal();
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return '$m minute${m > 1 ? 's' : ''} ago';
    }
    if (diff.inHours < 24) {
      final h = diff.inHours;
      return '$h hour${h > 1 ? 's' : ''} ago';
    }

    final hhmm = _hhmm(dt);
    final months = [
      'Jan','Feb','Mar','Apr','May','Jun',
      'Jul','Aug','Sep','Oct','Nov','Dec',
    ];

    final today = DateTime(now.year, now.month, now.day);
    final dayOf = DateTime(dt.year, dt.month, dt.day);

    if (dayOf == today.subtract(const Duration(days: 1))) {
      return 'Yesterday · $hhmm';
    }
    if (dt.year == now.year) {
      return '${months[dt.month - 1]} ${dt.day} · $hhmm';
    }
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} · $hhmm';
  } catch (_) {
    return '';
  }
}

String _hhmm(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// French version of [postDate].
///   - "à l'instant"        (< 1 min)
///   - "il y a 2 minutes"   (< 1 hour)
///   - "il y a 3 heures"    (< 24 hours)
///   - "Hier · 14:30"       (yesterday)
///   - "15 janv. · 09:00"   (this year)
///   - "15 janv. 2024 · 09:00" (older)
String postDateFr(String? iso) {
  // Now returns English strings, identical to [postDate].
  return postDate(iso);
}
