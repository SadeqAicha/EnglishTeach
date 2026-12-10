from django.urls import path
from .views import (
    QuizGenerateView,
    ClassQuizListCreateView,
    QuizDetailView,
    QuizPublishView,
    QuizDuplicateView,
    QuizCoverView,
    SubmitQuizView,
    MySubmissionView,
    QuizResultsView,
    QuizLeaderboardView,
    LeaderboardView,
    SubmissionDetailView,
    AllQuizzesView,
)

urlpatterns = [
    # AI generation
    path('quizzes/generate/', QuizGenerateView.as_view(), name='quiz-generate'),

    # All quizzes — global flat list (no duplication)
    path('quizzes/', AllQuizzesView.as_view(), name='all-quizzes'),

    # Class quizzes & class-level leaderboard
    path('classes/<uuid:class_id>/quizzes/', ClassQuizListCreateView.as_view(), name='class-quiz-list'),
    path('classes/<uuid:class_id>/leaderboard/', LeaderboardView.as_view(), name='class-leaderboard'),

    # Quiz CRUD
    path('quizzes/<uuid:quiz_id>/', QuizDetailView.as_view(), name='quiz-detail'),
    path('quizzes/<uuid:quiz_id>/cover/', QuizCoverView.as_view(), name='quiz-cover'),
    path('quizzes/<uuid:quiz_id>/publish/', QuizPublishView.as_view(), name='quiz-publish'),
    path('quizzes/<uuid:quiz_id>/duplicate/', QuizDuplicateView.as_view(), name='quiz-duplicate'),
    path('quizzes/<uuid:quiz_id>/submit/', SubmitQuizView.as_view(), name='quiz-submit'),
    path('quizzes/<uuid:quiz_id>/results/', QuizResultsView.as_view(), name='quiz-results'),
    path('quizzes/<uuid:quiz_id>/leaderboard/', QuizLeaderboardView.as_view(), name='quiz-leaderboard'),
    path('quizzes/<uuid:quiz_id>/my-submission/', MySubmissionView.as_view(), name='quiz-my-submission'),

    # Submission detail (for result screen)
    path('submissions/<uuid:submission_id>/', SubmissionDetailView.as_view(), name='submission-detail'),
]
