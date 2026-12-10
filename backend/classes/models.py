import uuid
import random
import string
from django.db import models
from django.conf import settings


def generate_class_code():
    chars = string.ascii_uppercase + string.digits
    while True:
        code = ''.join(random.choices(chars, k=6))
        if not Class.objects.filter(class_code=code).exists():
            return code


class Class(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    name = models.CharField(max_length=200)
    class_code = models.CharField(max_length=8, unique=True, editable=False)
    teacher = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='owned_classes',
        limit_choices_to={'role': 'Teacher'},
    )
    cover_image = models.ImageField(upload_to='covers/classes/', null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'class'
        unique_together = [('teacher', 'name')]

    def save(self, *args, **kwargs):
        if not self.class_code:
            self.class_code = generate_class_code()
        super().save(*args, **kwargs)

    def __str__(self):
        return f'{self.name} ({self.class_code})'


class Enrollment(models.Model):
    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    student = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name='enrollments',
        limit_choices_to={'role': 'Student'},
    )
    enrolled_class = models.ForeignKey(
        Class,
        on_delete=models.CASCADE,
        related_name='enrollments',
        db_column='class_id',
    )
    enrolled_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        db_table = 'enrollment'
        unique_together = [('student', 'enrolled_class')]

    def __str__(self):
        return f'{self.student.display_name} in {self.enrolled_class.name}'
