from io import BytesIO
from PIL import Image
import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from rest_framework.test import APIClient

from accounts.models import User
from classes.models import Class, Enrollment
from content.models import Lesson
from quizzes.models import Quiz


def _make_png_bytes():
    buf = BytesIO()
    Image.new('RGB', (40, 24), color=(59, 130, 196)).save(buf, format='PNG')
    return buf.getvalue()


@pytest.mark.django_db
def test_cover_upload_and_delete_for_class_lesson_quiz(tmp_path):
    with override_settings(MEDIA_ROOT=tmp_path):
        teacher = User.objects.create_user(
            email='teacher_cover@example.com',
            display_name='Teacher Cover',
            role='Teacher',
            password='Password123!',
        )
        other_teacher = User.objects.create_user(
            email='other_teacher@example.com',
            display_name='Other Teacher',
            role='Teacher',
            password='Password123!',
        )
        student = User.objects.create_user(
            email='student_cover@example.com',
            display_name='Student Cover',
            role='Student',
            password='Password123!',
        )

        cls = Class.objects.create(name='Grammar 101', teacher=teacher)
        Enrollment.objects.create(student=student, enrolled_class=cls)
        lesson = Lesson.objects.create(teacher=teacher, title='Past Tense', published=True)
        lesson.audience.add(cls)
        quiz = Quiz.objects.create(
            enrolled_class=cls,
            title='Past Tense Quiz',
            topic='Past Tense',
            level='B1',
            question_type='multiple_choice',
            created_by=teacher,
        )

        client = APIClient()

        # Student cannot upload a cover
        client.force_authenticate(user=student)
        bad_resp = client.post(
            f'/api/classes/{cls.id}/cover/',
            {'file': SimpleUploadedFile('cover.png', _make_png_bytes(), content_type='image/png')},
            format='multipart',
        )
        assert bad_resp.status_code == 403

        # Other teacher cannot upload to someone else's lesson
        client.force_authenticate(user=other_teacher)
        bad_lesson_resp = client.post(
            f'/api/lessons/{lesson.id}/cover/',
            {'file': SimpleUploadedFile('cover.png', _make_png_bytes(), content_type='image/png')},
            format='multipart',
        )
        assert bad_lesson_resp.status_code == 403

        # Owner teacher can upload cover to Class, Lesson, Quiz
        client.force_authenticate(user=teacher)

        for url in [
            f'/api/classes/{cls.id}/cover/',
            f'/api/lessons/{lesson.id}/cover/',
            f'/api/quizzes/{quiz.id}/cover/',
        ]:
            resp = client.post(
                url,
                {'file': SimpleUploadedFile('cover.png', _make_png_bytes(), content_type='image/png')},
                format='multipart',
            )
            assert resp.status_code == 200
            assert resp.data['cover_image'] and resp.data['cover_image'].startswith('/media/covers/')

        # Invalid file rejected
        invalid_resp = client.post(
            f'/api/classes/{cls.id}/cover/',
            {'file': SimpleUploadedFile('note.txt', b'not an image', content_type='text/plain')},
            format='multipart',
        )
        assert invalid_resp.status_code == 400

        # Serializers expose cover_image for teacher and enrolled student
        cls_list = client.get('/api/classes/')
        assert cls_list.status_code == 200
        assert cls_list.data[0]['cover_image'].startswith('/media/covers/classes/')

        lessons_list = client.get('/api/lessons/')
        assert lessons_list.status_code == 200
        assert lessons_list.data[0]['cover_image'].startswith('/media/covers/lessons/')

        quizzes_list = client.get('/api/quizzes/')
        assert quizzes_list.status_code == 200
        assert quizzes_list.data[0]['cover_image'].startswith('/media/covers/quizzes/')

        client.force_authenticate(user=student)
        enrolled_resp = client.get('/api/enrollments/my-classes/')
        assert enrolled_resp.status_code == 200
        assert enrolled_resp.data[0]['cover_image'].startswith('/media/covers/classes/')

        # Owner can delete covers
        client.force_authenticate(user=teacher)
        for url in [
            f'/api/classes/{cls.id}/cover/',
            f'/api/lessons/{lesson.id}/cover/',
            f'/api/quizzes/{quiz.id}/cover/',
        ]:
            del_resp = client.delete(url)
            assert del_resp.status_code == 200
            assert del_resp.data['cover_image'] is None
