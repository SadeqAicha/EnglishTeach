from io import BytesIO
from PIL import Image
import pytest
from django.core.files.uploadedfile import SimpleUploadedFile
from django.test import override_settings
from rest_framework.test import APIClient

from accounts.models import User
from classes.models import Class, Enrollment
from content.models import Announcement, AnnouncementAttachment, Lesson, LessonAttachment


def _make_png_bytes():
    buf = BytesIO()
    Image.new('RGB', (32, 32), color=(37, 99, 235)).save(buf, format='PNG')
    return buf.getvalue()


@pytest.mark.django_db
def test_lesson_and_announcement_attachments(tmp_path):
    with override_settings(MEDIA_ROOT=tmp_path):
        teacher = User.objects.create_user(
            email='teacher_att@example.com',
            display_name='Teacher Att',
            role='Teacher',
            password='Password123!',
        )
        other_teacher = User.objects.create_user(
            email='other_att@example.com',
            display_name='Other Att',
            role='Teacher',
            password='Password123!',
        )
        student = User.objects.create_user(
            email='student_att@example.com',
            display_name='Student Att',
            role='Student',
            password='Password123!',
        )

        cls = Class.objects.create(name='English B2', teacher=teacher)
        Enrollment.objects.create(student=student, enrolled_class=cls)
        lesson = Lesson.objects.create(teacher=teacher, title='Present Perfect', published=True)
        lesson.audience.add(cls)
        ann = Announcement.objects.create(teacher=teacher, title='Homework', body='Check the file', published=True)
        ann.audience.add(cls)

        client = APIClient()

        # Student cannot upload
        client.force_authenticate(user=student)
        r_forbid = client.post(
            f'/api/lessons/{lesson.id}/attachments/',
            {'file': SimpleUploadedFile('pic.png', _make_png_bytes(), content_type='image/png')},
            format='multipart',
        )
        assert r_forbid.status_code == 403

        # Other teacher cannot upload
        client.force_authenticate(user=other_teacher)
        r_other = client.post(
            f'/api/announcements/{ann.id}/attachment/',
            {'file': SimpleUploadedFile('slides.pptx', b'fake pptx', content_type='application/vnd.openxmlformats-officedocument.presentationml.presentation')},
            format='multipart',
        )
        assert r_other.status_code == 403

        # Owner teacher uploads image + pdf + pptx to lesson
        client.force_authenticate(user=teacher)
        r_img = client.post(
            f'/api/lessons/{lesson.id}/attachments/',
            {'file': SimpleUploadedFile('diagram.png', _make_png_bytes(), content_type='image/png')},
            format='multipart',
        )
        assert r_img.status_code == 201
        assert r_img.data['file_type'] == 'image'
        assert r_img.data['name'] == 'diagram.png'

        r_pdf = client.post(
            f'/api/lessons/{lesson.id}/attachments/',
            {'file': SimpleUploadedFile('grammar.pdf', b'%PDF-1.4 sample', content_type='application/pdf')},
            format='multipart',
        )
        assert r_pdf.status_code == 201
        assert r_pdf.data['file_type'] == 'document'

        r_ppt = client.post(
            f'/api/lessons/{lesson.id}/attachments/',
            {'file': SimpleUploadedFile('deck.pptx', b'PK\x03\x04pptx', content_type='application/vnd.openxmlformats-officedocument.presentationml.presentation')},
            format='multipart',
        )
        assert r_ppt.status_code == 201
        assert r_ppt.data['file_type'] == 'document'
        assert LessonAttachment.objects.filter(lesson=lesson).count() == 3

        # Unsupported extension rejected
        r_bad_ext = client.post(
            f'/api/lessons/{lesson.id}/attachments/',
            {'file': SimpleUploadedFile('script.exe', b'MZ', content_type='application/octet-stream')},
            format='multipart',
        )
        assert r_bad_ext.status_code == 400

        # Oversized file (> 15 MB) rejected
        big_file = SimpleUploadedFile('huge.pdf', b'x' * (15 * 1024 * 1024 + 1), content_type='application/pdf')
        r_big = client.post(
            f'/api/lessons/{lesson.id}/attachments/',
            {'file': big_file},
            format='multipart',
        )
        assert r_big.status_code == 400

        # Delete lesson attachment
        r_del = client.delete(f'/api/lessons/{lesson.id}/attachments/{r_pdf.data["id"]}/')
        assert r_del.status_code == 204
        assert LessonAttachment.objects.filter(lesson=lesson).count() == 2

        # Announcement single attachment: upload then replace
        r_ann1 = client.post(
            f'/api/announcements/{ann.id}/attachment/',
            {'file': SimpleUploadedFile('first.pdf', b'%PDF-1.4 one', content_type='application/pdf')},
            format='multipart',
        )
        assert r_ann1.status_code == 200
        assert r_ann1.data['name'] == 'first.pdf'

        r_ann2 = client.post(
            f'/api/announcements/{ann.id}/attachment/',
            {'file': SimpleUploadedFile('second.png', _make_png_bytes(), content_type='image/png')},
            format='multipart',
        )
        assert r_ann2.status_code == 200
        assert r_ann2.data['name'] == 'second.png'
        assert r_ann2.data['file_type'] == 'image'
        assert AnnouncementAttachment.objects.filter(announcement=ann).count() == 1

        # Enrolled student sees announcement attachment in /announcements/
        client.force_authenticate(user=student)
        anns_resp = client.get('/api/announcements/')
        assert anns_resp.status_code == 200
        assert anns_resp.data[0]['attachment']['name'] == 'second.png'

        # Teacher deletes announcement attachment
        client.force_authenticate(user=teacher)
        r_ann_del = client.delete(f'/api/announcements/{ann.id}/attachment/')
        assert r_ann_del.status_code == 200
        assert r_ann_del.data['attachment'] is None
        assert AnnouncementAttachment.objects.filter(announcement=ann).count() == 0
