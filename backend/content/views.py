import os
from django.conf import settings
from django.db import models as dj_models, transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from classes.models import Class, Enrollment
from notifications.models import Notification
from teachenglish.cover_utils import get_cover_url, save_cover_upload, remove_cover
from .attachment_utils import (
    prepare_attachment_upload,
    delete_stored_file,
    serialize_attachment,
)
from .models import (
    CourseMaterial,
    Announcement,
    AnnouncementAttachment,
    AnnouncementPoll,
    AnnouncementPollOption,
    AnnouncementPollVote,
    Lesson,
    LessonAttachment,
)
from .serializers import (
    CourseMaterialSerializer,
    CourseMaterialCreateSerializer,
    AnnouncementSerializer,
    AnnouncementListSerializer,
    LessonSerializer,
    LessonListSerializer,
    LessonCreateUpdateSerializer,
    serialize_poll,
)


class ContentPagination(PageNumberPagination):
    page_size = 50


def get_class_or_404(class_id):
    try:
        return Class.objects.get(pk=class_id)
    except Class.DoesNotExist:
        raise NotFound('Class not found.')


def check_class_access(cls, user):
    """Allow teacher-owner or enrolled student."""
    if user.role == 'Teacher':
        if cls.teacher != user:
            raise PermissionDenied('Access forbidden.')
    else:
        if not Enrollment.objects.filter(student=user, enrolled_class=cls).exists():
            raise PermissionDenied('Access forbidden.')


def require_teacher_owns(cls, user):
    if cls.teacher != user:
        raise PermissionDenied('Access forbidden.')


# ── Materials ────────────────────────────────────────────────────────────────

class MaterialListCreateView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, class_id):
        cls = get_class_or_404(class_id)
        check_class_access(cls, request.user)
        materials = cls.materials.all()
        paginator = ContentPagination()
        page = paginator.paginate_queryset(materials, request)
        serializer = CourseMaterialSerializer(page, many=True)
        return paginator.get_paginated_response(serializer.data)

    def post(self, request, class_id):
        cls = get_class_or_404(class_id)
        require_teacher_owns(cls, request.user)

        serializer = CourseMaterialCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        if data['material_type'] == 'link':
            url = data['url']
            file_size = None
        else:
            uploaded_file = data['file']
            from django.core.files.storage import default_storage
            file_name = default_storage.save(
                f'materials/{class_id}/{uploaded_file.name}', uploaded_file
            )
            url = default_storage.url(file_name)
            file_size = uploaded_file.size

        material = CourseMaterial.objects.create(
            enrolled_class=cls,
            teacher=request.user,
            material_type=data['material_type'],
            title=data['title'],
            url=url,
            file_size=file_size,
        )
        return Response(CourseMaterialSerializer(material).data, status=status.HTTP_201_CREATED)


class MaterialDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def _get_material(self, class_id, material_id, user):
        cls = get_class_or_404(class_id)
        require_teacher_owns(cls, user)
        try:
            return CourseMaterial.objects.get(pk=material_id, enrolled_class=cls)
        except CourseMaterial.DoesNotExist:
            raise NotFound('Material not found.')

    def put(self, request, class_id, material_id):
        material = self._get_material(class_id, material_id, request.user)
        material.title = request.data.get('title', material.title)
        material.save(update_fields=['title', 'updated_at'])
        return Response({'id': str(material.id), 'title': material.title, 'updated_at': material.updated_at})

    def delete(self, request, class_id, material_id):
        material = self._get_material(class_id, material_id, request.user)
        if material.material_type != 'link' and material.url:
            from django.core.files.storage import default_storage
            relative = material.url.lstrip('/')
            if default_storage.exists(relative):
                default_storage.delete(relative)
        material.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


# ── Announcements ─────────────────────────────────────────────────────────────

class AnnouncementListCreateView(APIView):
    """
    GET  /classes/<class_id>/announcements/  → announcements for this class
    POST /classes/<class_id>/announcements/  → create (class goes into audience)
    """
    permission_classes = [IsAuthenticated]

    def get(self, request, class_id):
        cls = get_class_or_404(class_id)
        check_class_access(cls, request.user)
        qs = Announcement.objects.filter(
            dj_models.Q(audience=cls) |
            dj_models.Q(audience_all=True, teacher=cls.teacher)
        ).prefetch_related('audience', 'poll__options__votes')
        if request.user.role != 'Teacher':
            qs = qs.filter(published=True)
        return Response(AnnouncementListSerializer(qs.distinct(), many=True, context={'request': request}).data)

    def post(self, request, class_id):
        cls = get_class_or_404(class_id)
        require_teacher_owns(cls, request.user)

        body = request.data.get('body', '')
        title = request.data.get('title', '')
        published = request.data.get('published', True)
        audience_all = request.data.get('audience_all', False)
        audience_ids = request.data.get('audience', [])

        if not body:
            from rest_framework.exceptions import ValidationError
            raise ValidationError({'body': 'Body is required.'})

        with transaction.atomic():
            ann = Announcement.objects.create(
                teacher=request.user,
                title=title,
                body=body,
                published=published,
                audience_all=audience_all,
                published_at=timezone.now() if published else None,
            )
            if not audience_all:
                if audience_ids:
                    audience = Class.objects.filter(
                        id__in=[str(i) for i in audience_ids],
                        teacher=request.user,
                    )
                else:
                    audience = [cls]
                ann.audience.set(audience)

            if published:
                student_ids = set()
                if audience_all:
                    for c in Class.objects.filter(teacher=request.user):
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                else:
                    for c in ann.audience.all():
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                Notification.objects.bulk_create([
                    Notification(
                        user_id=sid,
                        notification_type=Notification.NotificationType.NEW_ANNOUNCEMENT,
                        message=f'New announcement: {ann.body[:100]}',
                    )
                    for sid in student_ids
                ])

        if 'poll' in request.data:
            _upsert_poll(ann, request.data['poll'])

        return Response(
            AnnouncementListSerializer(ann, context={'request': request}).data,
            status=status.HTTP_201_CREATED,
        )


class AnnouncementDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def _get_announcement(self, class_id, announcement_id, user):
        try:
            ann = Announcement.objects.get(pk=announcement_id, teacher=user)
        except Announcement.DoesNotExist:
            raise NotFound('Announcement not found.')
        return ann

    def put(self, request, class_id, announcement_id):
        ann = self._get_announcement(class_id, announcement_id, request.user)
        ann.body = request.data.get('body', ann.body)
        ann.title = request.data.get('title', ann.title)
        ann.save(update_fields=['body', 'title', 'updated_at'])
        if 'poll' in request.data:
            _upsert_poll(ann, request.data['poll'])
        return Response(AnnouncementListSerializer(ann, context={'request': request}).data)

    def delete(self, request, class_id, announcement_id):
        ann = self._get_announcement(class_id, announcement_id, request.user)
        ann.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


# ── Lessons ───────────────────────────────────────────────────────────────────

def _get_teacher_classes(user):
    from classes.models import Class as ClassModel
    return ClassModel.objects.filter(teacher=user)


class LessonListCreateView(APIView):
    """
    GET  /classes/<class_id>/lessons/  → lessons whose audience includes this class
    POST /classes/<class_id>/lessons/  → create a lesson (class_id goes into audience)
    """
    permission_classes = [IsAuthenticated]

    def get(self, request, class_id):
        cls = get_class_or_404(class_id)
        check_class_access(cls, request.user)
        qs = Lesson.objects.filter(
            dj_models.Q(audience=cls) |
            dj_models.Q(audience_all=True, teacher=cls.teacher)
        )
        if request.user.role != 'Teacher':
            qs = qs.filter(published=True)
        return Response(LessonListSerializer(qs.distinct(), many=True).data)

    def post(self, request, class_id):
        cls = get_class_or_404(class_id)
        require_teacher_owns(cls, request.user)

        ser = LessonCreateUpdateSerializer(data=request.data)
        ser.is_valid(raise_exception=True)
        data = ser.validated_data

        with transaction.atomic():
            published = data.get('published', False)
            audience_all = data.get('audience_all', False)
            lesson = Lesson.objects.create(
                teacher=request.user,
                title=data['title'],
                description=data.get('description', ''),
                blocks=data.get('blocks', []),
                published=published,
                audience_all=audience_all,
                published_at=timezone.now() if published else None,
            )
            if not audience_all:
                audience_ids = data.get('audience', [])
                if audience_ids:
                    from classes.models import Class as ClassModel
                    audience = ClassModel.objects.filter(
                        id__in=[str(i) for i in audience_ids],
                        teacher=request.user,
                    )
                else:
                    audience = [cls]
                lesson.audience.set(audience)
            if published:
                student_ids = set()
                if audience_all:
                    for c in Class.objects.filter(teacher=request.user):
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                else:
                    for c in lesson.audience.all():
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                Notification.objects.bulk_create([
                    Notification(user_id=sid,
                        notification_type=Notification.NotificationType.NEW_ANNOUNCEMENT,
                        message=f'New lesson: {lesson.title}')
                    for sid in student_ids
                ])

        return Response(LessonSerializer(lesson).data, status=status.HTTP_201_CREATED)


class LessonDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def _get_lesson(self, lesson_id):
        try:
            return Lesson.objects.get(pk=lesson_id)
        except Lesson.DoesNotExist:
            raise NotFound('Lesson not found.')

    def _check_access(self, lesson, class_id, user):
        """Allow teacher-owner or student enrolled in an audience class (or all-class lesson)."""
        if user.role == 'Teacher':
            if lesson.teacher != user:
                raise PermissionDenied('Access forbidden.')
        else:
            enrolled_ids = Enrollment.objects.filter(
                student=user
            ).values_list('enrolled_class_id', flat=True)
            has_access = (
                lesson.audience.filter(id__in=enrolled_ids).exists()
                or (
                    lesson.audience_all
                    and Class.objects.filter(
                        id__in=enrolled_ids, teacher=lesson.teacher
                    ).exists()
                )
            )
            if not has_access:
                raise PermissionDenied('Access forbidden.')

    def get(self, request, class_id, lesson_id):
        lesson = self._get_lesson(lesson_id)
        self._check_access(lesson, class_id, request.user)
        if request.user.role != 'Teacher' and not lesson.published:
            raise PermissionDenied('Lesson not published.')
        return Response(LessonSerializer(lesson).data)

    def put(self, request, class_id, lesson_id):
        lesson = self._get_lesson(lesson_id)
        if lesson.teacher != request.user:
            raise PermissionDenied('Access forbidden.')

        ser = LessonCreateUpdateSerializer(data=request.data)
        ser.is_valid(raise_exception=True)
        data = ser.validated_data

        with transaction.atomic():
            lesson.title = data['title']
            lesson.description = data.get('description', lesson.description)
            lesson.blocks = data.get('blocks', lesson.blocks)
            lesson.audience_all = data.get('audience_all', lesson.audience_all)
            newly_published = data.get('published', False) and not lesson.published
            lesson.published = data.get('published', lesson.published)
            if newly_published:
                lesson.published_at = timezone.now()
            lesson.save()

            if not lesson.audience_all:
                audience_ids = data.get('audience', [])
                if audience_ids:
                    from classes.models import Class as ClassModel
                    audience = ClassModel.objects.filter(
                        id__in=[str(i) for i in audience_ids],
                        teacher=request.user,
                    )
                    lesson.audience.set(audience)

            if newly_published:
                student_ids = set()
                if lesson.audience_all:
                    for c in Class.objects.filter(teacher=request.user):
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                else:
                    for c in lesson.audience.all():
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                Notification.objects.bulk_create([
                    Notification(user_id=sid,
                        notification_type=Notification.NotificationType.NEW_ANNOUNCEMENT,
                        message=f'New lesson: {lesson.title}')
                    for sid in student_ids
                ])

        return Response(LessonSerializer(lesson).data)

    def delete(self, request, class_id, lesson_id):
        lesson = self._get_lesson(lesson_id)
        if lesson.teacher != request.user:
            raise PermissionDenied('Access forbidden.')
        lesson.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class LessonPublishView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request, class_id, lesson_id):
        try:
            lesson = Lesson.objects.get(pk=lesson_id, teacher=request.user)
        except Lesson.DoesNotExist:
            raise NotFound('Lesson not found.')
        if lesson.published:
            return Response({'detail': 'Already published.'}, status=status.HTTP_400_BAD_REQUEST)

        with transaction.atomic():
            lesson.published = True
            lesson.published_at = timezone.now()
            lesson.save(update_fields=['published', 'published_at'])
            student_ids = set()
            for c in lesson.audience.all():
                student_ids.update(c.enrollments.values_list('student_id', flat=True))
            Notification.objects.bulk_create([
                Notification(
                    user_id=sid,
                    notification_type=Notification.NotificationType.NEW_ANNOUNCEMENT,
                    message=f'New lesson: {lesson.title}',
                )
                for sid in student_ids
            ])

        return Response(LessonSerializer(lesson).data)


class LessonCoverView(APIView):
    permission_classes = [IsAuthenticated]

    def _get_owned_lesson(self, lesson_id, user):
        try:
            lesson = Lesson.objects.get(pk=lesson_id)
        except Lesson.DoesNotExist:
            raise NotFound('Lesson not found.')
        if lesson.teacher != user:
            raise PermissionDenied('Access forbidden.')
        return lesson

    def post(self, request, lesson_id, class_id=None):
        lesson = self._get_owned_lesson(lesson_id, request.user)
        return save_cover_upload(lesson, request)

    def delete(self, request, lesson_id, class_id=None):
        lesson = self._get_owned_lesson(lesson_id, request.user)
        return remove_cover(lesson)


# ── All Lessons ───────────────────────────────────────────────────────────────

class AllLessonsView(APIView):
    """
    Flat list — one entry per lesson, no duplication.
    Teacher : all lessons they created.
    Student : published lessons whose audience includes any enrolled class.
    """
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if request.user.role == 'Teacher':
            lessons = (
                Lesson.objects
                .filter(teacher=request.user)
                .prefetch_related('audience')
                .order_by('-created_at')
                .distinct()
            )
        else:
            enrolled_ids = Enrollment.objects.filter(
                student=request.user
            ).values_list('enrolled_class_id', flat=True)
            # audience_all lessons from any teacher of enrolled classes
            teacher_ids = Class.objects.filter(
                id__in=enrolled_ids
            ).values_list('teacher_id', flat=True).distinct()
            lessons = (
                Lesson.objects
                .filter(
                    published=True
                ).filter(
                    dj_models.Q(audience__in=enrolled_ids) |
                    dj_models.Q(audience_all=True, teacher_id__in=teacher_ids)
                )
                .prefetch_related('audience')
                .order_by('-created_at')
                .distinct()
            )

        return Response(LessonListSerializer(lessons, many=True).data)



# ── Announcement publish ─────────────────────────────────────────────────────

class AnnouncementPublishView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request, class_id, announcement_id):
        try:
            ann = Announcement.objects.get(pk=announcement_id, teacher=request.user)
        except Announcement.DoesNotExist:
            raise NotFound('Announcement not found.')
        if ann.published:
            return Response({'detail': 'Already published.'}, status=status.HTTP_400_BAD_REQUEST)

        with transaction.atomic():
            ann.published = True
            ann.published_at = timezone.now()
            ann.save(update_fields=['published', 'published_at'])
            student_ids = set()
            if ann.audience_all:
                for c in Class.objects.filter(teacher=request.user):
                    student_ids.update(c.enrollments.values_list('student_id', flat=True))
            else:
                for c in ann.audience.all():
                    student_ids.update(c.enrollments.values_list('student_id', flat=True))
            Notification.objects.bulk_create([
                Notification(
                    user_id=sid,
                    notification_type=Notification.NotificationType.NEW_ANNOUNCEMENT,
                    message=f'New announcement: {ann.body[:100]}',
                )
                for sid in student_ids
            ])

        return Response(AnnouncementListSerializer(ann).data)


# ── All Drafts (teacher only) ────────────────────────────────────────────────

class AllDraftsView(APIView):
    """
    Returns all draft content (lessons, quizzes, announcements) for the
    authenticated teacher, across all their classes.

    Response:
    {
      "lessons": [ {id, title, description, block_count, class_id, class_name, created_at, updated_at} ],
      "quizzes": [ {id, title, topic, level, class_id, class_name, created_at} ],
      "announcements": [ {id, body, class_id, class_name, created_at, updated_at} ]
    }
    """
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if request.user.role != 'Teacher':
            raise PermissionDenied('Only teachers can view drafts.')

        classes = Class.objects.filter(teacher=request.user).order_by('name')

        draft_lessons = []
        draft_quizzes = []
        draft_announcements = []

        for cls in classes:
            # Draft lessons — lessons where this class is in audience and not published
            for lesson in Lesson.objects.filter(
                teacher=request.user, published=False, audience=cls
            ).distinct():
                draft_lessons.append({
                    'id': str(lesson.id),
                    'title': lesson.title,
                    'description': lesson.description,
                    'cover_image': get_cover_url(lesson),
                    'block_count': len(lesson.blocks) if lesson.blocks else 0,
                    'audience_label': lesson.audience.count() == 1
                        and cls.name or f'{lesson.audience.count()} classes',
                    'audience_all': lesson.audience_all,
                    'class_id': str(cls.id),
                    'class_name': cls.name,
                    'created_at': lesson.created_at.isoformat(),
                    'updated_at': lesson.updated_at.isoformat(),
                })

            # Draft quizzes (published_at is null)
            from quizzes.models import Quiz
            for quiz in cls.quizzes.filter(published_at__isnull=True):
                draft_quizzes.append({
                    'id': str(quiz.id),
                    'title': quiz.title,
                    'topic': quiz.topic,
                    'level': quiz.level,
                    'cover_image': get_cover_url(quiz),
                    'class_id': str(cls.id),
                    'class_name': cls.name,
                    'created_at': quiz.created_at.isoformat(),
                })

            # Draft announcements — now teacher-owned, deduplicated
            for ann in Announcement.objects.filter(teacher=request.user, published=False, audience=cls).distinct():
                draft_announcements.append({
                    'id': str(ann.id),
                    'body': ann.body,
                    'class_id': str(cls.id),
                    'class_name': cls.name,
                    'created_at': ann.created_at.isoformat(),
                    'updated_at': ann.updated_at.isoformat(),
                })

        return Response({
            'lessons': draft_lessons,
            'quizzes': draft_quizzes,
            'announcements': draft_announcements,
        })


# ── Announcement global detail (delete/patch by id only) ─────────────────────

class AnnouncementGlobalDetailView(APIView):
    """
    GET    /announcements/<id>/ — view announcement (teacher-owner or enrolled student)
    PATCH  /announcements/<id>/ — edit title, body, published, audience
    DELETE /announcements/<id>/ — delete
    """
    permission_classes = [IsAuthenticated]

    def _get_ann(self, announcement_id, user):
        try:
            return Announcement.objects.get(pk=announcement_id, teacher=user)
        except Announcement.DoesNotExist:
            raise NotFound('Announcement not found.')

    def get(self, request, announcement_id):
        try:
            ann = Announcement.objects.prefetch_related('audience').get(pk=announcement_id)
        except Announcement.DoesNotExist:
            raise NotFound('Announcement not found.')
        if request.user.role == 'Teacher':
            if ann.teacher != request.user:
                raise PermissionDenied('Access forbidden.')
        else:
            enrolled_ids = Enrollment.objects.filter(
                student=request.user
            ).values_list('enrolled_class_id', flat=True)
            has_access = (
                ann.published
                and (
                    ann.audience.filter(id__in=enrolled_ids).exists()
                    or (
                        ann.audience_all
                        and Class.objects.filter(
                            id__in=enrolled_ids, teacher=ann.teacher
                        ).exists()
                    )
                )
            )
            if not has_access:
                raise PermissionDenied('Access forbidden.')
        return Response(AnnouncementListSerializer(ann, context={'request': request}).data)

    def patch(self, request, announcement_id):
        ann = self._get_ann(announcement_id, request.user)
        ann.title        = request.data.get('title',        ann.title)
        ann.body         = request.data.get('body',         ann.body)
        ann.audience_all = request.data.get('audience_all', ann.audience_all)
        if 'published' in request.data:
            pub = bool(request.data['published'])
            ann.published = pub
            if pub and ann.published_at is None:
                ann.published_at = timezone.now()
        ann.save()
        audience_ids = request.data.get('audience', None)
        if audience_ids is not None and not ann.audience_all:
            audience = Class.objects.filter(
                id__in=[str(i) for i in audience_ids],
                teacher=request.user,
            )
            ann.audience.set(audience)
        if 'poll' in request.data:
            _upsert_poll(ann, request.data['poll'])
        return Response(AnnouncementListSerializer(ann, context={'request': request}).data)

    def delete(self, request, announcement_id):
        ann = self._get_ann(announcement_id, request.user)
        ann.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


# ── All Announcements (global, no duplication) ────────────────────────────────

class AllAnnouncementsView(APIView):
    """
    GET  — flat list, one entry per announcement, no duplication.
    POST — create a single announcement with M2M audience.
    """
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if request.user.role == 'Teacher':
            announcements = (
                Announcement.objects
                .filter(teacher=request.user)
                .prefetch_related('audience')
                .order_by('-created_at')
                .distinct()
            )
        else:
            enrolled_ids = Enrollment.objects.filter(
                student=request.user
            ).values_list('enrolled_class_id', flat=True)
            teacher_ids = Class.objects.filter(
                id__in=enrolled_ids
            ).values_list('teacher_id', flat=True).distinct()
            announcements = (
                Announcement.objects
                .filter(published=True)
                .filter(
                    dj_models.Q(audience__in=enrolled_ids) |
                    dj_models.Q(audience_all=True, teacher_id__in=teacher_ids)
                )
                .prefetch_related('audience')
                .order_by('-published_at')
                .distinct()
            )

        return Response(
            AnnouncementListSerializer(announcements, many=True, context={'request': request}).data
        )

    def post(self, request):
        """Create a single announcement — backend handles audience, no duplication."""
        body_text    = request.data.get('body', '')
        title        = request.data.get('title', '')
        published    = bool(request.data.get('published', True))
        audience_all = request.data.get('audience_all', False)
        audience_ids = request.data.get('audience', [])

        if not body_text:
            from rest_framework.exceptions import ValidationError
            raise ValidationError({'body': 'Body is required.'})

        with transaction.atomic():
            ann = Announcement.objects.create(
                teacher=request.user,
                title=title,
                body=body_text,
                published=published,
                audience_all=audience_all,
                published_at=timezone.now() if published else None,
            )
            if not audience_all and audience_ids:
                audience = Class.objects.filter(
                    id__in=[str(i) for i in audience_ids],
                    teacher=request.user,
                )
                ann.audience.set(audience)

            if published:
                student_ids = set()
                if audience_all:
                    for c in Class.objects.filter(teacher=request.user):
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                else:
                    for c in ann.audience.all():
                        student_ids.update(c.enrollments.values_list('student_id', flat=True))
                Notification.objects.bulk_create([
                    Notification(
                        user_id=sid,
                        notification_type=Notification.NotificationType.NEW_ANNOUNCEMENT,
                        message=f'New announcement: {ann.body[:100]}',
                    )
                    for sid in student_ids
                ])

        if 'poll' in request.data:
            _upsert_poll(ann, request.data['poll'])

        return Response({'id': str(ann.id)}, status=status.HTTP_201_CREATED)


# ── Attachments (Lessons & Announcements) ────────────────────────────────────

class LessonAttachmentListCreateView(APIView):
    """
    GET  /lessons/<lesson_id>/attachments/  — list attachments
    POST /lessons/<lesson_id>/attachments/  — upload an image or document
    """
    permission_classes = [IsAuthenticated]

    def _get_lesson(self, lesson_id):
        try:
            return Lesson.objects.get(pk=lesson_id)
        except Lesson.DoesNotExist:
            raise NotFound('Lesson not found.')

    def get(self, request, lesson_id):
        lesson = self._get_lesson(lesson_id)
        if request.user.role == 'Teacher':
            if lesson.teacher != request.user:
                raise PermissionDenied('Access forbidden.')
        else:
            enrolled_ids = Enrollment.objects.filter(
                student=request.user
            ).values_list('enrolled_class_id', flat=True)
            has_access = (
                lesson.published
                and (
                    lesson.audience.filter(id__in=enrolled_ids).exists()
                    or (
                        lesson.audience_all
                        and Class.objects.filter(
                            id__in=enrolled_ids, teacher=lesson.teacher
                        ).exists()
                    )
                )
            )
            if not has_access:
                raise PermissionDenied('Access forbidden.')
        return Response([serialize_attachment(a) for a in lesson.attachments.all()])

    def post(self, request, lesson_id):
        lesson = self._get_lesson(lesson_id)
        if lesson.teacher != request.user:
            raise PermissionDenied('Access forbidden.')

        uploaded_file = request.FILES.get('file')
        original_name, file_type, file_size = prepare_attachment_upload(uploaded_file)

        att = LessonAttachment.objects.create(
            lesson=lesson,
            file=uploaded_file,
            original_name=original_name,
            file_type=file_type,
            file_size=file_size,
        )
        return Response(serialize_attachment(att), status=status.HTTP_201_CREATED)


class LessonAttachmentDetailView(APIView):
    """DELETE /lessons/<lesson_id>/attachments/<attachment_id>/"""
    permission_classes = [IsAuthenticated]

    def delete(self, request, lesson_id, attachment_id):
        try:
            att = LessonAttachment.objects.select_related('lesson').get(
                pk=attachment_id, lesson_id=lesson_id
            )
        except LessonAttachment.DoesNotExist:
            raise NotFound('Attachment not found.')
        if att.lesson.teacher != request.user:
            raise PermissionDenied('Access forbidden.')
        delete_stored_file(att.file)
        att.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class AnnouncementAttachmentView(APIView):
    """
    POST   /announcements/<announcement_id>/attachment/ — upload or replace single attachment
    DELETE /announcements/<announcement_id>/attachment/ — remove attachment
    """
    permission_classes = [IsAuthenticated]

    def _get_announcement(self, announcement_id, user):
        try:
            ann = Announcement.objects.get(pk=announcement_id)
        except Announcement.DoesNotExist:
            raise NotFound('Announcement not found.')
        if ann.teacher != user:
            raise PermissionDenied('Access forbidden.')
        return ann

    def post(self, request, announcement_id):
        ann = self._get_announcement(announcement_id, request.user)
        uploaded_file = request.FILES.get('file')
        original_name, file_type, file_size = prepare_attachment_upload(uploaded_file)

        # Replace existing attachment if present (max 1 attachment per announcement)
        try:
            existing = ann.attachment
            delete_stored_file(existing.file)
            existing.delete()
        except AnnouncementAttachment.DoesNotExist:
            pass

        att = AnnouncementAttachment.objects.create(
            announcement=ann,
            file=uploaded_file,
            original_name=original_name,
            file_type=file_type,
            file_size=file_size,
        )
        return Response(serialize_attachment(att), status=status.HTTP_200_OK)

    def delete(self, request, announcement_id):
        ann = self._get_announcement(announcement_id, request.user)
        try:
            existing = ann.attachment
            delete_stored_file(existing.file)
            existing.delete()
        except AnnouncementAttachment.DoesNotExist:
            pass
        return Response({'attachment': None}, status=status.HTTP_200_OK)


def _upsert_poll(ann, poll_data):
    """Create, update, or remove the poll attached to an announcement."""
    if poll_data is None:
        AnnouncementPoll.objects.filter(announcement=ann).delete()
        return

    if not isinstance(poll_data, dict):
        return

    question = str(poll_data.get('question', '')).strip()
    raw_options = poll_data.get('options') or []
    options = [
        str(o.get('text', o) if isinstance(o, dict) else o).strip()
        for o in raw_options
    ]
    options = [o for o in options if o]
    if not question or len(options) < 2:
        return

    allow_multiple = bool(poll_data.get('allow_multiple', False))
    poll, created = AnnouncementPoll.objects.update_or_create(
        announcement=ann,
        defaults={'question': question, 'allow_multiple': allow_multiple},
    )

    existing_opts = list(poll.options.all().order_by('order'))
    existing_texts = [o.text for o in existing_opts]
    if created or existing_texts != options:
        poll.options.all().delete()
        AnnouncementPollOption.objects.bulk_create([
            AnnouncementPollOption(poll=poll, text=text[:200], order=idx)
            for idx, text in enumerate(options[:8])
        ])


class AnnouncementPollVoteView(APIView):
    """POST /announcements/<announcement_id>/poll/vote/ — cast or toggle a poll vote."""
    permission_classes = [IsAuthenticated]

    def post(self, request, announcement_id):
        try:
            ann = Announcement.objects.prefetch_related('audience').get(pk=announcement_id)
        except Announcement.DoesNotExist:
            raise NotFound('Announcement not found.')

        if request.user.role == 'Teacher':
            if ann.teacher != request.user:
                raise PermissionDenied('Access forbidden.')
        else:
            enrolled_ids = Enrollment.objects.filter(
                student=request.user
            ).values_list('enrolled_class_id', flat=True)
            has_access = (
                ann.published
                and (
                    ann.audience.filter(id__in=enrolled_ids).exists()
                    or (
                        ann.audience_all
                        and Class.objects.filter(
                            id__in=enrolled_ids, teacher=ann.teacher
                        ).exists()
                    )
                )
            )
            if not has_access:
                raise PermissionDenied('Access forbidden.')

        try:
            poll = ann.poll
        except AnnouncementPoll.DoesNotExist:
            raise NotFound('This announcement has no poll.')

        option_id = request.data.get('option_id')
        if not option_id:
            return Response({'detail': 'option_id is required.'}, status=status.HTTP_400_BAD_REQUEST)

        try:
            option = poll.options.get(pk=option_id)
        except AnnouncementPollOption.DoesNotExist:
            raise NotFound('Poll option not found.')

        with transaction.atomic():
            existing = AnnouncementPollVote.objects.filter(option=option, user=request.user).first()
            if poll.allow_multiple:
                if existing:
                    existing.delete()
                else:
                    AnnouncementPollVote.objects.create(option=option, user=request.user)
            else:
                if existing:
                    existing.delete()
                else:
                    AnnouncementPollVote.objects.filter(
                        option__poll=poll, user=request.user
                    ).delete()
                    AnnouncementPollVote.objects.create(option=option, user=request.user)

        return Response(serialize_poll(poll, user=request.user))


class LessonGenerateView(APIView):
    """POST /lessons/generate/ — Teacher generates structured lesson blocks with AI."""
    permission_classes = [IsAuthenticated]

    def post(self, request):
        if request.user.role != 'Teacher':
            raise PermissionDenied('Only teachers can generate lessons.')
        description = (request.data.get('description') or '').strip()
        level = (request.data.get('level') or 'B1').strip()
        if len(description) < 3:
            return Response(
                {'detail': 'Please enter a lesson description.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        from analysis.ai_client import generate_lesson, AIUnavailableError
        try:
            result = generate_lesson(description=description, level=level)
        except AIUnavailableError as e:
            return Response(
                {'detail': str(e)},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )
        return Response(result, status=status.HTTP_200_OK)


# ── Comments (Lessons, Announcements, Quizzes) ───────────────────────────────

def _resolve_comment_target(target_type, target_id):
    """Returns (owner_user_id, target_title) or (None, None) if not found."""
    from .models import Lesson, Announcement
    from quizzes.models import Quiz
    if target_type == 'lesson':
        obj = Lesson.objects.filter(id=target_id).values('teacher_id', 'title').first()
        return (obj['teacher_id'], obj['title']) if obj else (None, None)
    if target_type == 'announcement':
        obj = Announcement.objects.filter(id=target_id).values('teacher_id', 'title').first()
        return (obj['teacher_id'], obj['title'] or 'Announcement') if obj else (None, None)
    if target_type == 'quiz':
        obj = Quiz.objects.filter(id=target_id).values('teacher_id', 'title').first()
        return (obj['teacher_id'], obj['title']) if obj else (None, None)
    return (None, None)


class CommentListCreateView(APIView):
    """
    GET  /comments/?target_type=lesson&target_id=<uuid>
    POST /comments/  { target_type, target_id, body, parent_id (optional) }
    """
    permission_classes = [IsAuthenticated]

    def get(self, request):
        from .models import Comment
        from .serializers import CommentSerializer

        target_type = (request.query_params.get('target_type') or '').strip()
        target_id   = (request.query_params.get('target_id') or '').strip()
        if target_type not in ('lesson', 'announcement', 'quiz') or not target_id:
            return Response(
                {'detail': 'target_type and target_id are required.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        owner_id, _ = _resolve_comment_target(target_type, target_id)
        qs = (
            Comment.objects.filter(
                target_type=target_type,
                target_id=target_id,
                parent__isnull=True,
            )
            .select_related('author')
            .prefetch_related('replies__author')
            .order_by('created_at')
        )
        serializer = CommentSerializer(
            qs, many=True, context={'request': request, 'owner_id': owner_id}
        )
        return Response(serializer.data)

    def post(self, request):
        from .models import Comment
        from .serializers import CommentSerializer
        from notifications.models import Notification

        target_type = (request.data.get('target_type') or '').strip()
        target_id   = (request.data.get('target_id') or '').strip()
        body        = (request.data.get('body') or '').strip()
        parent_id   = request.data.get('parent_id')

        if target_type not in ('lesson', 'announcement', 'quiz') or not target_id:
            return Response(
                {'detail': 'Invalid target_type or target_id.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if not body:
            return Response(
                {'detail': 'Comment body cannot be empty.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        owner_id, title = _resolve_comment_target(target_type, target_id)
        if owner_id is None:
            return Response(
                {'detail': 'Target not found.'},
                status=status.HTTP_404_NOT_FOUND,
            )

        parent = None
        if parent_id:
            parent = Comment.objects.filter(
                id=parent_id, target_type=target_type, target_id=target_id
            ).select_related('author').first()
            if not parent:
                return Response(
                    {'detail': 'Parent comment not found.'},
                    status=status.HTTP_404_NOT_FOUND,
                )
            # Flatten replies to 1 nesting level
            if parent.parent_id is not None:
                parent = parent.parent

        comment = Comment.objects.create(
            author=request.user,
            target_type=target_type,
            target_id=target_id,
            parent=parent,
            body=body,
        )

        # Send notifications
        notifs = []
        notified_ids = {request.user.id}
        if parent and parent.author_id not in notified_ids:
            notifs.append(Notification(
                user_id=parent.author_id,
                notification_type=Notification.NotificationType.NEW_COMMENT,
                message=f'{request.user.display_name} replied to your comment on "{title}"',
            ))
            notified_ids.add(parent.author_id)
        if owner_id not in notified_ids:
            notifs.append(Notification(
                user_id=owner_id,
                notification_type=Notification.NotificationType.NEW_COMMENT,
                message=f'{request.user.display_name} commented on "{title}"',
            ))
        if notifs:
            Notification.objects.bulk_create(notifs)

        serializer = CommentSerializer(
            comment, context={'request': request, 'owner_id': owner_id}
        )
        return Response(serializer.data, status=status.HTTP_201_CREATED)


class CommentDetailView(APIView):
    """
    PATCH  /comments/<uuid:comment_id>/  { body }
    DELETE /comments/<uuid:comment_id>/
    """
    permission_classes = [IsAuthenticated]

    def patch(self, request, comment_id):
        from .models import Comment
        from .serializers import CommentSerializer

        comment = Comment.objects.select_related('author').filter(id=comment_id).first()
        if not comment:
            return Response({'detail': 'Not found.'}, status=status.HTTP_404_NOT_FOUND)
        if comment.author_id != request.user.id:
            raise PermissionDenied('You can only edit your own comments.')

        body = (request.data.get('body') or '').strip()
        if not body:
            return Response(
                {'detail': 'Comment body cannot be empty.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        comment.body = body
        comment.save(update_fields=['body', 'updated_at'])

        owner_id, _ = _resolve_comment_target(comment.target_type, comment.target_id)
        serializer = CommentSerializer(
            comment, context={'request': request, 'owner_id': owner_id}
        )
        return Response(serializer.data)

    def delete(self, request, comment_id):
        from .models import Comment

        comment = Comment.objects.filter(id=comment_id).first()
        if not comment:
            return Response({'detail': 'Not found.'}, status=status.HTTP_404_NOT_FOUND)
        owner_id, _ = _resolve_comment_target(comment.target_type, comment.target_id)
        if request.user.id not in (comment.author_id, owner_id):
            raise PermissionDenied('You do not have permission to delete this comment.')

        comment.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)
