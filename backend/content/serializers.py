from rest_framework import serializers
from teachenglish.cover_utils import get_cover_url
from .attachment_utils import serialize_attachment
from .models import (
    CourseMaterial,
    Announcement,
    AnnouncementAttachment,
    AnnouncementPoll,
    AnnouncementPollOption,
    AnnouncementPollVote,
    Lesson,
    LessonAttachment,
)

ALLOWED_EXTENSIONS = {
    'document': ['pdf', 'docx'],
    'image': ['jpg', 'jpeg', 'png', 'gif'],
    'video': ['mp4', 'mov'],
    'link': [],
}
MAX_FILE_SIZE = 50 * 1024 * 1024  # 50 MB

ALLOWED_BLOCK_TYPES = {
    'text', 'image', 'link', 'tip',
    'section', 'vocabulary', 'grammar_rule', 'fill_gaps', 'dialogue', 'reading',
}


def _audience_label(obj):
    if obj.audience_all:
        return 'All'
    classes = list(obj.audience.all())
    if not classes:
        return ''
    return ', '.join(c.name for c in classes)


def _audience_classes(obj):
    if obj.audience_all:
        return []  # "All" — no specific list needed
    return [{'id': str(c.id), 'name': c.name} for c in obj.audience.all()]


class CourseMaterialSerializer(serializers.ModelSerializer):
    class Meta:
        model = CourseMaterial
        fields = ['id', 'material_type', 'title', 'url', 'file_size', 'created_at', 'updated_at']
        read_only_fields = ['id', 'url', 'file_size', 'created_at', 'updated_at']


class CourseMaterialCreateSerializer(serializers.Serializer):
    title = serializers.CharField(max_length=200)
    material_type = serializers.ChoiceField(choices=CourseMaterial.MaterialType.choices)
    file = serializers.FileField(required=False)
    url = serializers.URLField(required=False)

    def validate(self, data):
        material_type = data.get('material_type')
        if material_type == 'link':
            if not data.get('url'):
                raise serializers.ValidationError({'url': 'URL is required for link type.'})
        else:
            file = data.get('file')
            if not file:
                raise serializers.ValidationError({'file': 'File is required for this material type.'})
            if file.size > MAX_FILE_SIZE:
                raise serializers.ValidationError(
                    {'file': f'File exceeds the 50 MB limit. Uploaded: {file.size // (1024*1024)} MB.'}
                )
            ext = file.name.rsplit('.', 1)[-1].lower() if '.' in file.name else ''
            allowed = ALLOWED_EXTENSIONS.get(material_type, [])
            if ext not in allowed:
                raise serializers.ValidationError(
                    {'file': f'Unsupported file type. Allowed for {material_type}: {", ".join(allowed)}.'}
                )
        return data


class AnnouncementSerializer(serializers.ModelSerializer):
    class Meta:
        model = Announcement
        fields = ['id', 'body', 'published', 'published_at', 'created_at', 'updated_at']
        read_only_fields = ['id', 'published_at', 'created_at', 'updated_at']


class AnnouncementListSerializer(serializers.ModelSerializer):
    audience_ids     = serializers.SerializerMethodField()
    audience_label   = serializers.SerializerMethodField()
    audience_classes = serializers.SerializerMethodField()
    class_name       = serializers.SerializerMethodField()
    attachment       = serializers.SerializerMethodField()
    poll             = serializers.SerializerMethodField()

    class Meta:
        model = Announcement
        fields = ['id', 'title', 'body', 'published', 'published_at', 'created_at',
                  'audience_all', 'audience_ids', 'audience_label', 'audience_classes',
                  'class_name', 'attachment', 'poll']
        read_only_fields = ['id', 'published_at', 'created_at', 'attachment', 'poll']

    def get_audience_ids(self, obj):
        return [str(c.id) for c in obj.audience.all()]

    def get_audience_label(self, obj):
        if obj.audience_all:
            return 'All'
        classes = list(obj.audience.all())
        return ', '.join(c.name for c in classes) if classes else ''

    def get_audience_classes(self, obj):
        return _audience_classes(obj)

    def get_class_name(self, obj):
        if obj.audience_all:
            return 'All'
        classes = list(obj.audience.all())
        return ', '.join(c.name for c in classes) if classes else ''

    def get_attachment(self, obj):
        try:
            return serialize_attachment(obj.attachment)
        except AnnouncementAttachment.DoesNotExist:
            return None

    def get_poll(self, obj):
        try:
            poll = obj.poll
        except AnnouncementPoll.DoesNotExist:
            return None
        request = self.context.get('request')
        user = getattr(request, 'user', None)
        return serialize_poll(poll, user=user)


def serialize_poll(poll, user=None):
    options = list(poll.options.prefetch_related('votes').all().order_by('order'))
    total_votes = sum(opt.votes.count() for opt in options)
    # Count unique voters for clearer percentage/total display
    voter_ids = set()
    user_voted_ids = []
    serialized_options = []
    for opt in options:
        votes = list(opt.votes.all())
        count = len(votes)
        for v in votes:
            voter_ids.add(v.user_id)
            if user and user.is_authenticated and v.user_id == user.id:
                user_voted_ids.append(str(opt.id))
        serialized_options.append({
            'id': str(opt.id),
            'text': opt.text,
            'votes_count': count,
            'percentage': round(count * 100 / total_votes) if total_votes > 0 else 0,
        })
    return {
        'id': str(poll.id),
        'question': poll.question,
        'allow_multiple': poll.allow_multiple,
        'total_votes': len(voter_ids),
        'user_voted_option_ids': user_voted_ids,
        'options': serialized_options,
    }


# ── Lessons ───────────────────────────────────────────────────────────────────

class LessonBlockSerializer(serializers.Serializer):
    type = serializers.ChoiceField(choices=list(ALLOWED_BLOCK_TYPES))
    content = serializers.CharField(allow_blank=True)


class LessonSerializer(serializers.ModelSerializer):
    teacher_name     = serializers.CharField(source='teacher.display_name', read_only=True)
    block_count      = serializers.SerializerMethodField()
    audience_ids     = serializers.SerializerMethodField()
    audience_label   = serializers.SerializerMethodField()
    audience_classes = serializers.SerializerMethodField()
    cover_image      = serializers.SerializerMethodField()
    attachments      = serializers.SerializerMethodField()

    class Meta:
        model = Lesson
        fields = [
            'id', 'title', 'description', 'cover_image', 'blocks', 'attachments',
            'published', 'published_at',
            'teacher_name', 'block_count',
            'audience_all', 'audience_ids', 'audience_label', 'audience_classes',
            'created_at', 'updated_at',
        ]
        read_only_fields = [
            'id', 'cover_image', 'attachments', 'published_at', 'teacher_name', 'block_count',
            'audience_ids', 'audience_label', 'audience_classes',
            'created_at', 'updated_at',
        ]

    def get_block_count(self, obj):
        return len(obj.blocks) if obj.blocks else 0

    def get_audience_ids(self, obj):
        return [str(c.id) for c in obj.audience.all()]

    def get_audience_label(self, obj):
        return _audience_label(obj)

    def get_audience_classes(self, obj):
        return _audience_classes(obj)

    def get_cover_image(self, obj):
        return get_cover_url(obj)

    def get_attachments(self, obj):
        return [serialize_attachment(a) for a in obj.attachments.all()]


class LessonListSerializer(serializers.ModelSerializer):
    teacher_name     = serializers.CharField(source='teacher.display_name', read_only=True)
    block_count      = serializers.SerializerMethodField()
    audience_ids     = serializers.SerializerMethodField()
    audience_label   = serializers.SerializerMethodField()
    audience_classes = serializers.SerializerMethodField()
    cover_image      = serializers.SerializerMethodField()

    class Meta:
        model = Lesson
        fields = [
            'id', 'title', 'description', 'cover_image', 'published', 'published_at',
            'teacher_name', 'block_count',
            'audience_all', 'audience_ids', 'audience_label', 'audience_classes',
            'created_at',
        ]

    def get_block_count(self, obj):
        return len(obj.blocks) if obj.blocks else 0

    def get_audience_ids(self, obj):
        return [str(c.id) for c in obj.audience.all()]

    def get_audience_label(self, obj):
        return _audience_label(obj)

    def get_audience_classes(self, obj):
        return _audience_classes(obj)

    def get_cover_image(self, obj):
        return get_cover_url(obj)


class LessonCreateUpdateSerializer(serializers.Serializer):
    title        = serializers.CharField(max_length=200)
    description  = serializers.CharField(allow_blank=True, required=False, default='')
    blocks       = LessonBlockSerializer(many=True, required=False, default=list)
    published    = serializers.BooleanField(required=False, default=False)
    audience_all = serializers.BooleanField(required=False, default=False)
    audience     = serializers.ListField(
        child=serializers.UUIDField(), required=False, default=list
    )


class CommentReplySerializer(serializers.Serializer):
    """Flat serializer for comment replies."""
    def to_representation(self, obj):
        request = self.context.get('request')
        owner_id = self.context.get('owner_id')
        user_id = request.user.id if request and request.user.is_authenticated else None
        is_edited = (obj.updated_at - obj.created_at).total_seconds() > 2
        return {
            'id':           str(obj.id),
            'author_id':    str(obj.author_id),
            'author_name':  obj.author.display_name,
            'author_role':  obj.author.role,
            'target_type':  obj.target_type,
            'target_id':    str(obj.target_id),
            'parent_id':    str(obj.parent_id) if obj.parent_id else None,
            'body':         obj.body,
            'is_mine':      user_id == obj.author_id,
            'can_delete':   user_id in (obj.author_id, owner_id),
            'is_edited':    is_edited,
            'created_at':   obj.created_at.isoformat(),
            'updated_at':   obj.updated_at.isoformat(),
        }


class CommentSerializer(CommentReplySerializer):
    def to_representation(self, obj):
        data = super().to_representation(obj)
        replies_qs = obj.replies.select_related('author').order_by('created_at')
        data['replies'] = CommentReplySerializer(
            replies_qs, many=True, context=self.context
        ).data
        return data
