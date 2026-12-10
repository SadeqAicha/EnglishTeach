import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

final notificationsProvider = FutureProvider<List<dynamic>>((ref) async {
  final resp = await ref.read(dioProvider).get('/notifications/');
  return resp.data as List<dynamic>;
});

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  IconData _iconFor(String type) {
    switch (type) {
      case 'new_quiz': return Icons.quiz_rounded;
      case 'new_announcement': return Icons.campaign_rounded;
      case 'exercises_ready': return Icons.fitness_center_rounded;
      case 'new_comment': return Icons.chat_bubble_rounded;
      default: return Icons.notifications_rounded;
    }
  }

  Color _colorFor(String type) {
    switch (type) {
      case 'new_quiz': return AppTheme.accentQuiz;
      case 'new_announcement': return AppTheme.accentAnnounce;
      case 'exercises_ready': return AppTheme.accentVocabulary;
      case 'new_comment': return AppTheme.primary;
      default: return AppTheme.primaryDark;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifAsync = ref.watch(notificationsProvider);
    return Scaffold(
      body: Column(children: [
        BlueHeader(title: 'Notifications', subtitle: 'Stay up to date'),
        const SizedBox(height: 20),
        Expanded(
          child: notifAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(message: e.toString(), onRetry: () => ref.invalidate(notificationsProvider)),
            data: (notifs) => notifs.isEmpty
                ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Icon(Icons.notifications_off_outlined, size: 64, color: AppTheme.emptyIcon),
                    SizedBox(height: 16),
                    Text('No new notifications', style: TextStyle(color: Colors.grey)),
                  ]))
                : RefreshIndicator(
                    onRefresh: () async => ref.invalidate(notificationsProvider),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: notifs.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final n = notifs[i];
                        final color = _colorFor(n['notification_type']);
                        final isChallenge = n['notification_type'] == 'challenge_invite';
                        return AppCard(
                          onTap: isChallenge
                              ? () => context.push('/student/challenges')
                              : null,
                          child: Row(children: [
                            RoundIcon(icon: _iconFor(n['notification_type']), color: color, size: 46),
                            const SizedBox(width: 14),
                            Expanded(child: Text(n['message'], style: const TextStyle(fontSize: 14))),
                            IconButton(
                              icon: Icon(Icons.check_circle_outline, color: color),
                              onPressed: () async {
                                await ref.read(dioProvider).post('/notifications/${n['id']}/read/');
                                ref.invalidate(notificationsProvider);
                              },
                            ),
                          ]),
                        );
                      },
                    ),
                  ),
          ),
        ),
      ]),
    );
  }
}
