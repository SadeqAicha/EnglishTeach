import uuid
from django.db import models
from django.conf import settings


class PersonalizedExercise(models.Model):
    class ErrorCategory(models.TextChoices):
        GRAMMAR = 'Grammar', 'Grammar'
        VOCABULARY = 'Vocabulary', 'Vocabulary'
        CONJUGATION = 'Conjugation', 'Conjugation'
        SPELLING = 'Spelling', 'Spelling'

    class ProficiencyBand(models.TextChoices):
        A1 = 'A1', 'A1'
        A2 = 'A2', 'A2'
        B1 = 'B1', 'B1'
        B2 = 'B2', 'B2'
        C1 = 'C1', 'C1'
        C2 = 'C2', 'C2'

    class Status(models.TextChoices):
        PENDING = 'pending', 'Pending'
        COMPLETED = 'completed', 'Completed'

    class Result(models.TextChoices):
        CORRECT = 'correct', 'Correct'
        INCORRECT = 'incorrect', 'Incorrect'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    student = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='exercises',
    )
    error_category = models.CharField(max_length=12, choices=ErrorCategory.choices)
    proficiency_band = models.CharField(max_length=2, choices=ProficiencyBand.choices)
    prompt = models.TextField()
    correct_answer = models.TextField()
    options = models.JSONField(null=True, blank=True)
    status = models.CharField(max_length=10, choices=Status.choices, default=Status.PENDING)
    result = models.CharField(max_length=10, choices=Result.choices, null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'personalized_exercise'
        indexes = [
            models.Index(fields=['student', 'status', 'error_category']),
        ]

    def __str__(self):
        return f'Exercise ({self.error_category}) for {self.student.display_name}'
