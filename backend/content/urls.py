from django.urls import path
from .views import (
    MaterialListCreateView,
    MaterialDetailView,
    AnnouncementListCreateView,
    AnnouncementDetailView,
    AnnouncementPublishView,
    AnnouncementGlobalDetailView,
    LessonListCreateView,
    LessonDetailView,
    LessonPublishView,
    LessonCoverView,
    LessonAttachmentListCreateView,
    LessonAttachmentDetailView,
    AnnouncementAttachmentView,
    AllLessonsView,
    AllDraftsView,
    AllAnnouncementsView,
    AnnouncementPollVoteView,
    LessonGenerateView,
    CommentListCreateView,
    CommentDetailView,
)

urlpatterns = [
    # Materials
    path('classes/<uuid:class_id>/materials/', MaterialListCreateView.as_view(), name='material-list'),
    path('classes/<uuid:class_id>/materials/<uuid:material_id>/', MaterialDetailView.as_view(), name='material-detail'),

    # Announcements
    path('classes/<uuid:class_id>/announcements/', AnnouncementListCreateView.as_view(), name='announcement-list'),
    path('classes/<uuid:class_id>/announcements/<uuid:announcement_id>/', AnnouncementDetailView.as_view(), name='announcement-detail'),
    path('classes/<uuid:class_id>/announcements/<uuid:announcement_id>/publish/', AnnouncementPublishView.as_view(), name='announcement-publish'),

    # Lessons — per-class
    path('classes/<uuid:class_id>/lessons/', LessonListCreateView.as_view(), name='lesson-list'),
    path('classes/<uuid:class_id>/lessons/<uuid:lesson_id>/', LessonDetailView.as_view(), name='lesson-detail'),
    path('classes/<uuid:class_id>/lessons/<uuid:lesson_id>/publish/', LessonPublishView.as_view(), name='lesson-publish'),
    path('classes/<uuid:class_id>/lessons/<uuid:lesson_id>/cover/', LessonCoverView.as_view(), name='class-lesson-cover'),

    # Lessons — all classes aggregated (for the Lessons bottom-nav tab)
    path('lessons/', AllLessonsView.as_view(), name='all-lessons'),
    path('lessons/generate/', LessonGenerateView.as_view(), name='lesson-generate'),
    path('lessons/<uuid:lesson_id>/cover/', LessonCoverView.as_view(), name='lesson-cover'),
    path('lessons/<uuid:lesson_id>/attachments/', LessonAttachmentListCreateView.as_view(), name='lesson-attachments'),
    path('lessons/<uuid:lesson_id>/attachments/<uuid:attachment_id>/', LessonAttachmentDetailView.as_view(), name='lesson-attachment-detail'),

    # Announcements — global flat list (no duplication)
    path('announcements/', AllAnnouncementsView.as_view(), name='all-announcements'),
    path('announcements/<uuid:announcement_id>/', AnnouncementGlobalDetailView.as_view(), name='announcement-global-detail'),
    path('announcements/<uuid:announcement_id>/attachment/', AnnouncementAttachmentView.as_view(), name='announcement-attachment'),
    path('announcements/<uuid:announcement_id>/poll/vote/', AnnouncementPollVoteView.as_view(), name='announcement-poll-vote'),

    # Drafts — all draft content for the teacher
    path('drafts/', AllDraftsView.as_view(), name='all-drafts'),

    # Comments — Lessons, Announcements & Quizzes
    path('comments/', CommentListCreateView.as_view(), name='comment-list-create'),
    path('comments/<uuid:comment_id>/', CommentDetailView.as_view(), name='comment-detail'),
]
