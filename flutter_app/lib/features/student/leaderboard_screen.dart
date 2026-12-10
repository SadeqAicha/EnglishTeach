import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

final _leaderboardProvider = FutureProvider.family<List<dynamic>, String>((ref, classId) async {
  final resp = await ref.read(dioProvider).get('/classes/$classId/leaderboard/');
  return resp.data as List<dynamic>;
});

class LeaderboardScreen extends ConsumerWidget {
  final String classId;
  const LeaderboardScreen({super.key, required this.classId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lbAsync = ref.watch(_leaderboardProvider(classId));

    return Scaffold(
      body: Column(children: [
        BlueHeader(title: 'Leaderboard', subtitle: 'Class rankings'),
        const SizedBox(height: 20),
        Expanded(
          child: lbAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(message: e.toString(), onRetry: () => ref.invalidate(_leaderboardProvider(classId))),
            data: (entries) => entries.isEmpty
                ? const Center(child: Text('No scores yet.', style: TextStyle(color: Colors.grey)))
                : RefreshIndicator(
                    onRefresh: () async => ref.invalidate(_leaderboardProvider(classId)),
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: entries.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final e = entries[i];
                        final rank = e['rank'] as int;
                        const colors = [Colors.amber, Colors.grey, AppTheme.accentSpelling];
                        final medalColor = rank <= 3 ? colors[rank - 1] : AppTheme.surfaceAltAccent;
                        final textColor = rank <= 3 ? Colors.white : AppTheme.primaryDark;
                        return AppCard(
                          child: Row(children: [
                            Container(
                              width: 42, height: 42,
                              decoration: BoxDecoration(color: medalColor, shape: BoxShape.circle),
                              child: Center(child: Text('$rank',
                                  style: TextStyle(fontWeight: FontWeight.bold, color: textColor, fontSize: 16))),
                            ),
                            const SizedBox(width: 14),
                            Expanded(child: Text(e['display_name'],
                                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: AppTheme.primaryDark))),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryDark.withAlpha(15),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '${(e['average_score'] as num).toStringAsFixed(1)}%',
                                style: const TextStyle(fontWeight: FontWeight.bold, color: AppTheme.primaryDark),
                              ),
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
