import uuid
from django.db import models
from django.conf import settings
from django.utils import timezone


class Quiz(models.Model):
    class Level(models.TextChoices):
        A1 = 'A1', 'A1'
        A2 = 'A2', 'A2'
        B1 = 'B1', 'B1'
        B2 = 'B2', 'B2'
        C1 = 'C1', 'C1'
        C2 = 'C2', 'C2'

    class QuestionType(models.TextChoices):
        MULTIPLE_CHOICE = 'multiple_choice', 'Multiple Choice'
        FILL_IN_THE_BLANK = 'fill_in_the_blank', 'Fill in the Blank'
        TRUE_FALSE = 'true_false', 'True/False'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    enrolled_class = models.ForeignKey(
        'classes.Class',
        on_delete=models.CASCADE,
        related_name='quizzes',
        db_column='class_id',
        null=True,
        blank=True,
    )
    target_classes = models.ManyToManyField(
        'classes.Class',
        related_name='targeted_quizzes',
        blank=True,
    )
    audience_all = models.BooleanField(default=False)
    title = models.CharField(max_length=200)
    topic = models.CharField(max_length=200)
    level = models.CharField(max_length=2, choices=Level.choices)
    question_type = models.CharField(max_length=20, choices=QuestionType.choices)
    deadline = models.DateTimeField(null=True, blank=True)
    published_at = models.DateTimeField(null=True, blank=True)
    description = models.TextField(blank=True, default='')
    cover_image = models.ImageField(upload_to='covers/quizzes/', null=True, blank=True)
    # Optional per-question countdown (seconds). NULL = no timer.
    time_limit_seconds = models.PositiveIntegerField(null=True, blank=True)
    created_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        related_name='created_quizzes',
    )
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'quiz'

    def __str__(self):
        return self.title

    @property
    def is_published(self):
        return self.published_at is not None

    @property
    def is_expired(self):
        if self.deadline is None:
            return False
        return timezone.now() >= self.deadline


class Question(models.Model):
    class QuestionType(models.TextChoices):
        MULTIPLE_CHOICE = 'multiple_choice', 'Multiple Choice'
        FILL_IN_THE_BLANK = 'fill_in_the_blank', 'Fill in the Blank'
        TRUE_FALSE = 'true_false', 'True/False'

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    quiz = models.ForeignKey(Quiz, on_delete=models.CASCADE, related_name='questions')
    prompt = models.TextField()
    correct_answer = models.TextField()
    options = models.JSONField(null=True, blank=True)
    question_type = models.CharField(max_length=20, choices=QuestionType.choices)

    class Meta:
        db_table = 'question'

    def __str__(self):
        return f'Q: {self.prompt[:50]}'


class Submission(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    quiz = models.ForeignKey(Quiz, on_delete=models.CASCADE, related_name='submissions')
    student = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='submissions',
    )
    score = models.DecimalField(max_digits=5, decimal_places=2)
    submitted_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'submission'
        unique_together = [('quiz', 'student')]

    def __str__(self):
        return f'{self.student.display_name} - {self.quiz.title}: {self.score}%'


class SubmissionAnswer(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    submission = models.ForeignKey(Submission, on_delete=models.CASCADE, related_name='answers')
    question = models.ForeignKey(Question, on_delete=models.CASCADE, related_name='submission_answers')
    student_answer = models.TextField()
    is_correct = models.BooleanField()
    # Seconds the student spent on this question (None if no timer was set)
    time_spent_seconds = models.PositiveIntegerField(null=True, blank=True)
    error_category = models.CharField(max_length=20, null=True, blank=True)

    class Meta:
        db_table = 'submission_answer'

    def __str__(self):
        return f'Answer to {self.question.prompt[:30]}: {"correct" if self.is_correct else "wrong"}'
