import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../api/api_client.dart';

// ── Unread notification count ─────────────────────────────────────────────────

/// Returns the number of unread notifications for the current user.
/// Refreshed on every contentRefreshTick so the badge stays in sync.
final unreadNotifCountProvider = FutureProvider<int>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  try {
    final resp = await ref.read(dioProvider).get('/notifications/');
    final list = resp.data as List<dynamic>;
    return list.where((n) => n is Map && n['is_read'] == false).length;
  } catch (_) {
    return 0;
  }
});

// ── Active (live / pending) challenges for the current user ──────────────────

/// Returns all live or pending challenges for the current user.
final activeChallengesProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  ref.keepAlive();
  ref.watch(contentRefreshTickProvider);
  try {
    final resp = await ref.read(dioProvider).get('/challenges/');
    return (resp.data as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .where((c) => c['status'] == 'active' || c['status'] == 'pending')
        .toList();
  } catch (_) {
    return [];
  }
});

/// Returns the first live or pending challenge if any, or null.
final activeChallengeProvider =
    FutureProvider<Map<String, dynamic>?>((ref) async {
  final list = await ref.watch(activeChallengesProvider.future);
  return list.isEmpty ? null : list.first;
});
