import uuid
from django.db import models
from django.conf import settings


class Notification(models.Model):
    class NotificationType(models.TextChoices):
        NEW_QUIZ = 'new_quiz', 'New Quiz'
        NEW_ANNOUNCEMENT = 'new_announcement', 'New Announcement'
        EXERCISES_READY = 'exercises_ready', 'Exercises Ready'
        CHALLENGE_INVITE   = 'challenge_invite',   'Challenge Invite'
        CHALLENGE_ACCEPTED = 'challenge_accepted', 'Challenge Accepted'
        CHALLENGE_DECLINED = 'challenge_declined', 'Challenge Declined'
        NEW_COMMENT        = 'new_comment',        'New Comment'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='notifications',
    )
    notification_type = models.CharField(max_length=20, choices=NotificationType.choices)
    message = models.TextField()
    is_read = models.BooleanField(default=False)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'notification'
        indexes = [
            models.Index(fields=['user', 'is_read', '-created_at']),
        ]
        ordering = ['-created_at']

    def __str__(self):
        return f'Notification for {self.user.display_name}: {self.notification_type}'
