import os
from io import BytesIO
from PIL import Image, UnidentifiedImageError
from django.core.files.storage import default_storage
from rest_framework import status
from rest_framework.exceptions import ValidationError
from rest_framework.response import Response

ALLOWED_COVER_EXTENSIONS = {'jpg', 'jpeg', 'png', 'webp', 'gif'}
MAX_COVER_SIZE = 10 * 1024 * 1024  # 10 MB


def get_cover_url(instance, field_name='cover_image'):
    field = getattr(instance, field_name, None)
    if not field:
        return None
    try:
        return field.url
    except ValueError:
        return None


def validate_cover_file(uploaded_file):
    if uploaded_file is None:
        raise ValidationError({'file': 'An image file is required.'})
    if uploaded_file.size > MAX_COVER_SIZE:
        raise ValidationError({'file': 'Image exceeds the 10 MB limit.'})
    ext = uploaded_file.name.rsplit('.', 1)[-1].lower() if '.' in uploaded_file.name else ''
    if ext not in ALLOWED_COVER_EXTENSIONS:
        raise ValidationError({
            'file': f'Unsupported image type. Allowed: {", ".join(sorted(ALLOWED_COVER_EXTENSIONS))}.'
        })
    try:
        raw = uploaded_file.read()
        img = Image.open(BytesIO(raw))
        img.verify()
    except (UnidentifiedImageError, Exception):
        raise ValidationError({'file': 'Invalid or corrupted image file.'})
    finally:
        uploaded_file.seek(0)


def delete_old_cover(instance, field_name='cover_image'):
    field = getattr(instance, field_name, None)
    if field and field.name and default_storage.exists(field.name):
        default_storage.delete(field.name)


def save_cover_upload(instance, request, field_name='cover_image'):
    uploaded_file = request.FILES.get('file') or request.FILES.get('cover_image')
    validate_cover_file(uploaded_file)
    delete_old_cover(instance, field_name)

    ext = uploaded_file.name.rsplit('.', 1)[-1].lower() if '.' in uploaded_file.name else 'jpg'
    uploaded_file.name = f'{instance.pk}.{ext}'
    setattr(instance, field_name, uploaded_file)
    instance.save(update_fields=[field_name])
    return Response({'cover_image': get_cover_url(instance, field_name)}, status=status.HTTP_200_OK)


def remove_cover(instance, field_name='cover_image'):
    delete_old_cover(instance, field_name)
    setattr(instance, field_name, None)
    instance.save(update_fields=[field_name])
    return Response({'cover_image': None}, status=status.HTTP_200_OK)
