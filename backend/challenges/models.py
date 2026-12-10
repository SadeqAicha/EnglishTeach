import uuid
from django.db import models
from django.conf import settings
from quizzes.models import Quiz, Question


class Challenge(models.Model):
    class Status(models.TextChoices):
        PENDING   = 'pending',   'Pending'    # created by teacher, students can join
        ACTIVE    = 'active',    'Active'     # game in progress
        FINISHED  = 'finished',  'Finished'   # time is up / all questions done
        CANCELLED = 'cancelled', 'Cancelled'  # cancelled by teacher

    id               = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    quiz             = models.ForeignKey(Quiz, on_delete=models.CASCADE, related_name='challenges')
    teacher          = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='created_challenges'
    )
    target_class     = models.ForeignKey(
        'classes.Class', on_delete=models.CASCADE, related_name='challenges'
    )
    status           = models.CharField(max_length=10, choices=Status.choices, default=Status.PENDING)
    duration_minutes = models.PositiveIntegerField(default=10)
    created_at       = models.DateTimeField(auto_now_add=True)
    started_at       = models.DateTimeField(null=True, blank=True)
    finished_at      = models.DateTimeField(null=True, blank=True)

    class Meta:
        db_table = 'challenge'
        ordering = ['-created_at']

    def __str__(self):
        return f'Challenge by {self.teacher.display_name} — {self.quiz.title} [{self.status}]'


class ChallengeParticipant(models.Model):
    """One row per student who joins the challenge."""
    id          = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    challenge   = models.ForeignKey(Challenge, on_delete=models.CASCADE, related_name='participants')
    student     = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='challenge_participations'
    )
    score       = models.PositiveIntegerField(default=0)
    # index of the last question this student completed (0-based, -1 = not started)
    current_question_index = models.IntegerField(default=-1)
    joined_at   = models.DateTimeField(auto_now_add=True)
    finished_at = models.DateTimeField(null=True, blank=True)

    class Meta:
        db_table = 'challenge_participant'
        unique_together = [('challenge', 'student')]

    def __str__(self):
        return f'{self.student.display_name} in {self.challenge_id} — score {self.score}'


class ChallengeAnswer(models.Model):
    """One answer per student per question."""
    id                 = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    challenge          = models.ForeignKey(Challenge, on_delete=models.CASCADE, related_name='answers')
    question           = models.ForeignKey(Question, on_delete=models.CASCADE, related_name='challenge_answers')
    player             = models.ForeignKey(
        settings.AUTH_USER_MODEL, on_delete=models.CASCADE, related_name='challenge_answers'
    )
    student_answer     = models.TextField()
    is_correct         = models.BooleanField()
    time_spent_seconds = models.PositiveIntegerField(null=True, blank=True)
    answered_at        = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'challenge_answer'
        unique_together = [('challenge', 'question', 'player')]

    def __str__(self):
        return f'{self.player.display_name} — {"✓" if self.is_correct else "✗"}'
