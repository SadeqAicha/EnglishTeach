import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../auth/auth_state.dart';
import '../widgets/main_scaffold.dart';
import '../../features/auth/login_screen.dart';
import '../../features/auth/register_screen.dart';
import '../../features/teacher/teacher_dashboard_screen.dart';
import '../../features/teacher/create_edit_class_screen.dart';
import '../../features/teacher/class_detail_screen.dart';
import '../../features/teacher/quiz_builder_screen.dart';
import '../../features/teacher/quiz_review_screen.dart';
import '../../features/teacher/quiz_preview_screen.dart';
import '../../features/teacher/quiz_results_screen.dart';
import '../../features/teacher/class_error_report_screen.dart';
import '../../features/teacher/class_settings_screen.dart';
import '../../features/teacher/student_profile_screen.dart';
import '../../features/teacher/class_students_screen.dart';
import '../../features/shared/quiz_detail_screen.dart';
import '../../features/student/student_dashboard_screen.dart';
import '../../features/student/class_feed_screen.dart';
import '../../features/student/quiz_list_screen.dart';
import '../../features/student/quiz_attempt_screen.dart';
import '../../features/student/quiz_result_screen.dart';
import '../../features/student/student_error_report_screen.dart';
import '../../features/student/quiz_corrections_screen.dart';
import '../../features/student/exercises_screen.dart';
import '../../features/student/exercise_attempt_screen.dart';
import '../../features/student/leaderboard_screen.dart';
import '../../features/student/quiz_leaderboard_screen.dart';
import '../../features/teacher/lesson_editor_screen.dart';
import '../../features/student/lesson_view_screen.dart';
import '../../features/shared/all_content_screen.dart';
import '../../features/shared/announcement_detail_screen.dart';
import '../../features/shared/drafts_screen.dart';
import '../../features/profile/profile_screen.dart';
import '../../features/notifications/notifications_screen.dart';
import '../../features/challenges/challenges_screen.dart';
import '../../features/challenges/new_challenge_screen.dart';
import '../../features/challenges/challenge_duel_screen.dart';
import '../../features/challenges/challenge_monitor_screen.dart';

class _AuthRefreshNotifier extends ChangeNotifier {
  _AuthRefreshNotifier(Ref ref) {
    ref.listen<AuthState>(authStateProvider, (prev, next) {
      if (prev?.isAuthenticated != next.isAuthenticated ||
          prev?.user?.role != next.user?.role) {
        notifyListeners();
      }
    });
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _AuthRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: '/login',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final authState = ref.read(authStateProvider);
      final isAuthenticated = authState.isAuthenticated;
      final loc = state.matchedLocation;
      final isAuthPage = loc == '/login' || loc == '/register';
      if (!isAuthenticated && !isAuthPage) return '/login';
      if (isAuthenticated && isAuthPage) {
        return authState.user?.isTeacher == true
            ? '/teacher/dashboard'
            : '/student/dashboard';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login',    builder: (_, __) => const LoginScreen()),
      GoRoute(path: '/register', builder: (_, __) => const RegisterScreen()),
      
      // â”€â”€ Notifications (shared between teacher & student) â”€â”€â”€â”€â”€â”€
      GoRoute(path: '/notifications', builder: (_, __) => const NotificationsScreen()),
      GoRoute(
        path: '/announcements/:id',
        builder: (_, s) => AnnouncementDetailScreen(
          announcementId: s.pathParameters['id']!,
        ),
      ),
      // â”€â”€ Challenges shared (student duel) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      GoRoute(
        path: '/challenges/:id/duel',
        builder: (_, s) => ChallengeDuelScreen(challengeId: s.pathParameters['id']!),
      ),
      // â”€â”€ Challenges (teacher) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      GoRoute(
        path: '/teacher/challenges',
        builder: (_, __) => const ChallengesScreen(),
      ),
      GoRoute(
        path: '/teacher/challenges/new',
        builder: (_, __) => const NewChallengeScreen(),
      ),
      GoRoute(
        path: '/teacher/challenges/:id/monitor',
        builder: (_, s) => ChallengeMonitorScreen(challengeId: s.pathParameters['id']!),
      ),
      // â”€â”€ Challenges (student) â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      GoRoute(
        path: '/student/challenges',
        builder: (_, __) => const ChallengesScreen(),
      ),

      // â”€â”€ Quiz & Submission routes (root stack â€” reachable from shell & challenges) â”€â”€
      GoRoute(
        path: '/teacher/quizzes/:id/edit',
        builder: (_, s) => QuizReviewScreen(quizId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/teacher/quizzes/:id/preview',
        builder: (_, s) => QuizPreviewScreen(quizId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/teacher/quizzes/:id/detail',
        builder: (_, s) => QuizDetailScreen(quizId: s.pathParameters['id']!, isTeacher: true),
      ),
      GoRoute(
        path: '/teacher/quizzes/:id/results',
        builder: (_, s) => QuizResultsScreen(quizId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/teacher/quizzes/:id/leaderboard',
        builder: (_, s) => QuizLeaderboardScreen(quizId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/teacher/quizzes/:id/error-report',
        builder: (_, s) => ClassErrorReportScreen(quizId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/student/quizzes/:id/attempt',
        builder: (_, s) => QuizAttemptScreen(quizId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/student/quizzes/:id/detail',
        builder: (_, s) => QuizDetailScreen(quizId: s.pathParameters['id']!, isTeacher: false),
      ),
      GoRoute(
        path: '/student/quizzes/:id/result',
        builder: (_, s) => QuizResultScreen(submissionId: s.uri.queryParameters['submissionId']!),
      ),
      GoRoute(
        path: '/student/quizzes/:id/leaderboard',
        builder: (_, s) => QuizLeaderboardScreen(
          quizId: s.pathParameters['id']!,
          quizTitle: s.extra as String?,
        ),
      ),
      GoRoute(
        path: '/student/submissions/:id/error-report',
        builder: (_, s) => StudentErrorReportScreen(submissionId: s.pathParameters['id']!),
      ),
      GoRoute(
        path: '/student/submissions/:id/corrections',
        builder: (_, s) => QuizCorrectionsScreen(submissionId: s.pathParameters['id']!),
      ),

      // â”€â”€ Teacher shell â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => MainScaffold(shell: shell, isTeacher: true),
        branches: [
          // Tab 0 â€” Classes (keeps full sub-navigation stack)
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/teacher/dashboard',
              builder: (_, __) => const TeacherDashboardScreen(),
            ),
            GoRoute(
              path: '/teacher/classes/new',
              builder: (_, __) => const CreateEditClassScreen(),
            ),
            GoRoute(
              path: '/teacher/classes/:id',
              builder: (_, s) => ClassDetailScreen(classId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/teacher/classes/:id/edit',
              builder: (_, s) => CreateEditClassScreen(classId: s.pathParameters['id']),
            ),
            GoRoute(
              path: '/teacher/classes/:id/settings',
              builder: (_, s) => ClassSettingsScreen(classId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/teacher/classes/:id/students-list',
              builder: (_, s) => ClassStudentsScreen(classId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/teacher/classes/:id/students/:studentId',
              builder: (_, s) => StudentProfileScreen(
                classId: s.pathParameters['id']!,
                studentId: s.pathParameters['studentId']!,
              ),
            ),
            GoRoute(
              path: '/teacher/quizzes/new',
              builder: (_, s) {
                final params = s.uri.queryParameters;
                return QuizBuilderScreen(
                  classId: params['classId'],
                  extraClassIds: params['extraClassIds']
                      ?.split(',')
                      .where((e) => e.isNotEmpty)
                      .toList(),
                  classNames: params['classNames']
                      ?.split('|')
                      .where((e) => e.isNotEmpty)
                      .toList(),
                );
              },
            ),
            GoRoute(
              path: '/teacher/classes/:id/lessons/new',
              builder: (_, s) => LessonEditorScreen(
                classId: s.pathParameters['id']!,
                className: s.uri.queryParameters['className'],
                initialClassIds: s.extra is List<String>
                    ? s.extra as List<String>
                    : null,
              ),
            ),
            GoRoute(
              path: '/teacher/classes/:id/lessons/:lessonId',
              builder: (_, s) => LessonViewScreen(
                classId: s.pathParameters['id']!,
                lessonId: s.pathParameters['lessonId']!,
              ),
            ),
            GoRoute(
              path: '/teacher/classes/:id/lessons/:lessonId/edit',
              builder: (_, s) => LessonEditorScreen(
                classId: s.pathParameters['id']!,
                lessonId: s.pathParameters['lessonId'],
                className: s.uri.queryParameters['className'],
              ),
            ),
          ]),
          // Tab 1 â€” All Content (lessons + quizzes + announcements)
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/teacher/lessons',
              builder: (_, s) => AllContentScreen(
                initialTab: s.uri.queryParameters['tab'],
              ),
            ),
            GoRoute(
              path: '/teacher/drafts',
              builder: (_, s) => DraftsScreen(
                initialTab: s.uri.queryParameters['tab'],
              ),
            ),
          ]),
          // Tab 2 â€” Profile
          StatefulShellBranch(routes: [
            GoRoute(path: '/profile', builder: (_, __) => const ProfileScreen()),
          ]),
        ],
      ),

      // â”€â”€ Student shell â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€â”€
      StatefulShellRoute.indexedStack(
        builder: (_, __, shell) => MainScaffold(shell: shell, isTeacher: false),
        branches: [
          // Tab 0 â€” Home
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/student/dashboard',
              builder: (_, __) => const StudentDashboardScreen(),
            ),
            GoRoute(
              path: '/student/classes/:id',
              builder: (_, s) => ClassFeedScreen(classId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/student/classes/:id/quizzes',
              builder: (_, s) => QuizListScreen(classId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/student/classes/:id/leaderboard',
              builder: (_, s) => LeaderboardScreen(classId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '/student/classes/:id/students-list',
              builder: (_, s) => ClassStudentsScreen(
                classId: s.pathParameters['id']!,
                readOnly: true,
              ),
            ),
            GoRoute(
              path: '/student/classes/:id/lessons/:lessonId',
              builder: (_, s) => LessonViewScreen(
                classId: s.pathParameters['id']!,
                lessonId: s.pathParameters['lessonId']!,
              ),
            ),
          ]),
          // Tab 1 â€” All Content (lessons + quizzes + announcements)
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/student/lessons',
              builder: (_, __) => const AllContentScreen(),
            ),
          ]),
          // Tab 2 â€” Exercises
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/student/exercises',
              builder: (_, __) => const ExercisesScreen(),
            ),
            GoRoute(
              path: '/student/exercises/:id',
              builder: (_, s) => ExerciseAttemptScreen(exerciseId: s.pathParameters['id']!),
            ),
          ]),
          // Tab 3 â€” Profile
          StatefulShellBranch(routes: [
            GoRoute(path: '/student/profile', builder: (_, __) => const ProfileScreen()),
          ]),
        ],
      ),
    ],
  );
});
