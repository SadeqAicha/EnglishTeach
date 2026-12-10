from django.urls import path
from .views import (
    ClassListCreateView,
    ClassDetailView,
    ClassCoverView,
    JoinClassView,
    MyClassesView,
    LeaveClassView,
    ClassStudentsView,
    StudentDetailView,
    StudentSubmissionsView,
)

urlpatterns = [
    path('classes/', ClassListCreateView.as_view(), name='class-list-create'),
    path('classes/<uuid:pk>/', ClassDetailView.as_view(), name='class-detail'),
    path('classes/<uuid:pk>/cover/', ClassCoverView.as_view(), name='class-cover'),
    path('classes/<uuid:pk>/students/', ClassStudentsView.as_view(), name='class-students'),
    path('classes/<uuid:pk>/students/<uuid:student_id>/', StudentDetailView.as_view(), name='student-detail'),
    path('classes/<uuid:pk>/students/<uuid:student_id>/submissions/', StudentSubmissionsView.as_view(), name='student-submissions'),
    path('enrollments/join/', JoinClassView.as_view(), name='enrollment-join'),
    path('enrollments/my-classes/', MyClassesView.as_view(), name='enrollment-my-classes'),
    path('enrollments/<uuid:class_id>/leave/', LeaveClassView.as_view(), name='enrollment-leave'),
]
