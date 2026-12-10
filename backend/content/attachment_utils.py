import os
import uuid
from io import BytesIO
from PIL import Image, UnidentifiedImageError
from django.core.files.storage import default_storage
from rest_framework.exceptions import ValidationError

ALLOWED_IMAGE_EXTENSIONS = {'jpg', 'jpeg', 'png', 'webp', 'gif'}
ALLOWED_DOC_EXTENSIONS = {'pdf', 'ppt', 'pptx', 'doc', 'docx', 'xls', 'xlsx', 'txt'}
ALLOWED_ATTACHMENT_EXTENSIONS = ALLOWED_IMAGE_EXTENSIONS | ALLOWED_DOC_EXTENSIONS
MAX_ATTACHMENT_SIZE = 15 * 1024 * 1024  # 15 MB


def validate_attachment_file(uploaded_file):
    """
    Validates an uploaded attachment (image or document).
    Returns (ext, file_type) where file_type is 'image' or 'document'.
    """
    if uploaded_file is None:
        raise ValidationError({'file': 'A file is required.'})
    if uploaded_file.size > MAX_ATTACHMENT_SIZE:
        raise ValidationError({'file': 'File exceeds the 15 MB limit.'})

    name = uploaded_file.name or ''
    ext = name.rsplit('.', 1)[-1].lower() if '.' in name else ''
    if ext not in ALLOWED_ATTACHMENT_EXTENSIONS:
        allowed = ', '.join(sorted(ALLOWED_ATTACHMENT_EXTENSIONS))
        raise ValidationError({'file': f'Unsupported file type ".{ext}". Allowed: {allowed}.'})

    if ext in ALLOWED_IMAGE_EXTENSIONS:
        try:
            raw = uploaded_file.read()
            img = Image.open(BytesIO(raw))
            img.verify()
        except (UnidentifiedImageError, Exception):
            raise ValidationError({'file': 'Invalid or corrupted image file.'})
        finally:
            uploaded_file.seek(0)
        return ext, 'image'

    return ext, 'document'


def prepare_attachment_upload(uploaded_file):
    """
    Validates the file, records original name & size, and renames the file
    to a clean UUID while preserving extension.
    Returns (original_name, file_type, file_size).
    """
    ext, file_type = validate_attachment_file(uploaded_file)
    original_name = os.path.basename(uploaded_file.name or f'file.{ext}')[:255]
    file_size = uploaded_file.size
    uploaded_file.name = f'{uuid.uuid4()}.{ext}'
    return original_name, file_type, file_size


def delete_stored_file(file_field):
    if file_field and file_field.name and default_storage.exists(file_field.name):
        default_storage.delete(file_field.name)


def serialize_attachment(att):
    if att is None:
        return None
    try:
        url = att.file.url
    except ValueError:
        url = None
    return {
        'id': str(att.id),
        'url': url,
        'name': att.original_name or os.path.basename(att.file.name),
        'file_type': att.file_type,
        'file_size': att.file_size,
        'uploaded_at': att.uploaded_at.isoformat() if att.uploaded_at else None,
    }
