import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/app_card.dart';
import '../../core/widgets/error_banner.dart';
import '../../core/theme/app_theme.dart';

final exercisesProvider = FutureProvider<List<dynamic>>((ref) async {
  final resp = await ref.read(dioProvider).get('/exercises/my-exercises/');
  return resp.data as List<dynamic>;
});

class ExercisesScreen extends ConsumerWidget {
  const ExercisesScreen({super.key});

  Color _colorForCategory(String category) {
    switch (category) {
      case 'Grammar':     return AppTheme.accentGrammar;
      case 'Vocabulary':  return AppTheme.accentVocabulary;
      case 'Conjugation': return AppTheme.accentConjugation;
      case 'Spelling':    return AppTheme.accentSpelling;
      default:            return AppTheme.primaryDark;
    }
  }

  IconData _iconForCategory(String category) {
    switch (category) {
      case 'Grammar':     return Icons.rule_rounded;
      case 'Vocabulary':  return Icons.menu_book_rounded;
      case 'Conjugation': return Icons.sync_alt_rounded;
      case 'Spelling':    return Icons.spellcheck_rounded;
      default:            return Icons.school_rounded;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exercisesAsync = ref.watch(exercisesProvider);
    return Scaffold(
      body: Column(children: [
        BlueHeader(title: 'My Exercises', subtitle: 'Practice your weak areas'),
        const SizedBox(height: 20),
        Expanded(
          child: exercisesAsync.when(
            loading: () => const LoadingCenter(),
            error: (e, _) => ErrorBanner(message: e.toString(), onRetry: () => ref.invalidate(exercisesProvider)),
            data: (exercises) {
              if (exercises.isEmpty) {
                return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  const Icon(Icons.check_circle_outline, size: 64, color: AppTheme.emptyIcon),
                  const SizedBox(height: 16),
                  const Text('All caught up!', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppTheme.mutedForeground)),
                  const SizedBox(height: 8),
                  const Text('Complete a quiz to get personalized exercises', style: TextStyle(color: Colors.grey)),
                ]));
              }
              return ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: exercises.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final ex = exercises[i] as Map<String, dynamic>;
                  final category = ex['error_category'] as String? ?? '';
                  final color = _colorForCategory(category);
                  return AppCard(
                    onTap: () async {
                      await context.push('/student/exercises/${ex['id']}');
                      ref.invalidate(exercisesProvider);
                    },
                    child: Row(children: [
                      RoundIcon(icon: _iconForCategory(category), color: color, size: 48),
                      const SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(ex['prompt'] as String? ?? '',
                            maxLines: 2, overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppTheme.primaryDark)),
                        const SizedBox(height: 4),
                        Row(children: [
                          Chip(label: Text(category), padding: EdgeInsets.zero),
                          const SizedBox(width: 6),
                          Chip(label: Text(ex['proficiency_band']?.toString() ?? ''), padding: EdgeInsets.zero),
                        ]),
                      ])),
                      Icon(Icons.arrow_forward_ios_rounded, size: 16, color: color),
                    ]),
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }
}
