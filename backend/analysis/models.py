import uuid
from django.db import models
from django.conf import settings


class ErrorReport(models.Model):
    class AnalysisStatus(models.TextChoices):
        PENDING = 'pending', 'Pending'
        COMPLETE = 'complete', 'Complete'
        FAILED = 'failed', 'Failed'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    submission = models.OneToOneField(
        'quizzes.Submission',
        on_delete=models.CASCADE,
        related_name='error_report',
    )
    student = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='error_reports',
    )
    grammar_count = models.IntegerField(default=0)
    vocabulary_count = models.IntegerField(default=0)
    conjugation_count = models.IntegerField(default=0)
    spelling_count = models.IntegerField(default=0)
    total_errors = models.IntegerField(default=0)
    analysis_status = models.CharField(
        max_length=10,
        choices=AnalysisStatus.choices,
        default=AnalysisStatus.PENDING,
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'error_report'

    def __str__(self):
        return f'ErrorReport for submission {self.submission_id}'

    def get_percentages(self):
        if self.total_errors == 0:
            return {'grammar': 0.0, 'vocabulary': 0.0, 'conjugation': 0.0, 'spelling': 0.0}
        return {
            'grammar': round(self.grammar_count / self.total_errors * 100, 1),
            'vocabulary': round(self.vocabulary_count / self.total_errors * 100, 1),
            'conjugation': round(self.conjugation_count / self.total_errors * 100, 1),
            'spelling': round(self.spelling_count / self.total_errors * 100, 1),
        }


class AnalysisQueue(models.Model):
    class Status(models.TextChoices):
        PENDING = 'pending', 'Pending'
        PROCESSING = 'processing', 'Processing'
        FAILED = 'failed', 'Failed'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    submission = models.OneToOneField(
        'quizzes.Submission',
        on_delete=models.CASCADE,
        related_name='analysis_queue',
    )
    status = models.CharField(max_length=12, choices=Status.choices, default=Status.PENDING)
    retry_count = models.IntegerField(default=0)
    next_retry_at = models.DateTimeField(auto_now_add=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'analysis_queue'
        indexes = [
            models.Index(fields=['status', 'next_retry_at']),
        ]

    def __str__(self):
        return f'AnalysisQueue for submission {self.submission_id} ({self.status})'
