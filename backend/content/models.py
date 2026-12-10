import uuid
from django.db import models
from django.conf import settings


class CourseMaterial(models.Model):
    class MaterialType(models.TextChoices):
        DOCUMENT = 'document', 'Document'
        IMAGE = 'image', 'Image'
        VIDEO = 'video', 'Video'
        LINK = 'link', 'Link'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    enrolled_class = models.ForeignKey(
        'classes.Class',
        on_delete=models.CASCADE,
        related_name='materials',
        db_column='class_id',
    )
    teacher = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='uploaded_materials',
    )
    material_type = models.CharField(max_length=10, choices=MaterialType.choices)
    title = models.CharField(max_length=200)
    url = models.TextField()
    file_size = models.IntegerField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'course_material'
        ordering = ['-created_at']

    def __str__(self):
        return self.title


class Announcement(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    teacher = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='announcements',
    )
    title = models.CharField(max_length=200, blank=True, default='')
    body = models.TextField()
    published = models.BooleanField(default=True)
    published_at = models.DateTimeField(null=True, blank=True)

    # Audience — same pattern as Lesson
    audience = models.ManyToManyField(
        'classes.Class',
        related_name='audience_announcements',
        blank=True,
    )
    audience_all = models.BooleanField(default=False)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'announcement'
        ordering = ['-created_at']

    def __str__(self):
        return f'Announcement by {self.teacher}: {self.body[:50]}'


class AnnouncementAttachment(models.Model):
    """Single attachment (image or document) at the end of an announcement."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    announcement = models.OneToOneField(
        Announcement,
        on_delete=models.CASCADE,
        related_name='attachment',
    )
    file = models.FileField(upload_to='attachments/announcements/')
    original_name = models.CharField(max_length=255, blank=True, default='')
    file_type = models.CharField(max_length=16, default='document')
    file_size = models.IntegerField(null=True, blank=True)
    uploaded_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'announcement_attachment'

    def __str__(self):
        return f'{self.original_name} ({self.announcement_id})'


class AnnouncementPoll(models.Model):
    """Optional poll attached to an announcement."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    announcement = models.OneToOneField(
        Announcement,
        on_delete=models.CASCADE,
        related_name='poll',
    )
    question = models.CharField(max_length=300)
    allow_multiple = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'announcement_poll'

    def __str__(self):
        return f'Poll: {self.question[:50]}'


class AnnouncementPollOption(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    poll = models.ForeignKey(
        AnnouncementPoll,
        on_delete=models.CASCADE,
        related_name='options',
    )
    text = models.CharField(max_length=200)
    order = models.PositiveIntegerField(default=0)

    class Meta:
        db_table = 'announcement_poll_option'
        ordering = ['order']

    def __str__(self):
        return self.text


class AnnouncementPollVote(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    option = models.ForeignKey(
        AnnouncementPollOption,
        on_delete=models.CASCADE,
        related_name='votes',
    )
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='poll_votes',
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'announcement_poll_vote'
        unique_together = ('option', 'user')


class Lesson(models.Model):
    """
    A lesson created by a teacher.
    It is NOT tied to a specific class — the audience M2M field
    determines which classes (and their students) can see it.
    enrolled_class is kept nullable for backward-compat with old URLs.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    teacher = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='created_lessons',
    )
    title = models.CharField(max_length=200)
    description = models.TextField(blank=True, default='')
    cover_image = models.ImageField(upload_to='covers/lessons/', null=True, blank=True)
    blocks = models.JSONField(default=list)
    published = models.BooleanField(default=False)
    published_at = models.DateTimeField(null=True, blank=True)

    # Audience: which classes can see this lesson
    audience = models.ManyToManyField(
        'classes.Class',
        related_name='audience_lessons',
        blank=True,
    )
    # If True, all current AND future classes of this teacher can see the lesson
    audience_all = models.BooleanField(default=False)

    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'lesson'
        ordering = ['-created_at']

    def __str__(self):
        return self.title


class LessonAttachment(models.Model):
    """Image or document attachment embedded in a lesson."""

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    lesson = models.ForeignKey(
        Lesson,
        on_delete=models.CASCADE,
        related_name='attachments',
    )
    file = models.FileField(upload_to='attachments/lessons/')
    original_name = models.CharField(max_length=255, blank=True, default='')
    file_type = models.CharField(max_length=16, default='document')
    file_size = models.IntegerField(null=True, blank=True)
    uploaded_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'lesson_attachment'
        ordering = ['uploaded_at']

    def __str__(self):
        return f'{self.original_name} ({self.lesson_id})'


class Comment(models.Model):
    class TargetType(models.TextChoices):
        LESSON       = 'lesson',       'Lesson'
        ANNOUNCEMENT = 'announcement', 'Announcement'
        QUIZ         = 'quiz',         'Quiz'

    id          = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    author      = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='comments',
    )
    target_type = models.CharField(max_length=20, choices=TargetType.choices)
    target_id   = models.UUIDField(db_index=True)
    parent      = models.ForeignKey(
        'self',
        null=True,
        blank=True,
        on_delete=models.CASCADE,
        related_name='replies',
    )
    body        = models.TextField()
    created_at  = models.DateTimeField(auto_now_add=True)
    updated_at  = models.DateTimeField(auto_now=True)

    class Meta:
        db_table = 'comment'
        ordering = ['created_at']
        indexes = [
            models.Index(fields=['target_type', 'target_id', 'created_at']),
        ]

    def __str__(self):
        return f'Comment by {self.author_id} on {self.target_type}:{self.target_id}'
