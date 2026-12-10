from django.urls import path
from .views import SubmissionErrorReportView, ClassErrorReportView, TeacherOverviewView

app_name = 'analysis'

urlpatterns = [
    path('submissions/<uuid:submission_id>/error-report/', SubmissionErrorReportView.as_view(), name='submission-error-report'),
    path('quizzes/<uuid:quiz_id>/class-error-report/', ClassErrorReportView.as_view(), name='class-error-report'),
    path('teacher/overview/', TeacherOverviewView.as_view(), name='teacher-overview'),
]
