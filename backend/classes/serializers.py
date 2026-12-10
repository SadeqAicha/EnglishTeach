from rest_framework import serializers
from teachenglish.cover_utils import get_cover_url
from .models import Class, Enrollment


class ClassSerializer(serializers.ModelSerializer):
    student_count = serializers.SerializerMethodField()
    cover_image = serializers.SerializerMethodField()

    class Meta:
        model = Class
        fields = ['id', 'name', 'class_code', 'student_count', 'cover_image', 'created_at']
        read_only_fields = ['id', 'class_code', 'student_count', 'cover_image', 'created_at']

    def get_student_count(self, obj):
        return obj.enrollments.count()

    def get_cover_image(self, obj):
        return get_cover_url(obj)


class ClassCreateSerializer(serializers.ModelSerializer):
    class Meta:
        model = Class
        fields = ['name']

    def validate_name(self, value):
        teacher = self.context['request'].user
        qs = Class.objects.filter(teacher=teacher, name=value)
        if self.instance:
            qs = qs.exclude(pk=self.instance.pk)
        if qs.exists():
            raise serializers.ValidationError('You already have a class with this name.')
        return value

    def create(self, validated_data):
        return Class.objects.create(teacher=self.context['request'].user, **validated_data)


class EnrollmentSerializer(serializers.ModelSerializer):
    class_name = serializers.CharField(source='enrolled_class.name', read_only=True)
    teacher_display_name = serializers.CharField(source='enrolled_class.teacher.display_name', read_only=True)
    class_id = serializers.UUIDField(source='enrolled_class.id', read_only=True)
    cover_image = serializers.SerializerMethodField()

    class Meta:
        model = Enrollment
        fields = ['class_id', 'class_name', 'teacher_display_name', 'cover_image', 'enrolled_at']

    def get_cover_image(self, obj):
        return get_cover_url(obj.enrolled_class)


class ClassStudentSerializer(serializers.ModelSerializer):
    """Serializes an enrollment with student details, for the teacher's student list."""
    student_id = serializers.UUIDField(source='student.id', read_only=True)
    display_name = serializers.CharField(source='student.display_name', read_only=True)
    email = serializers.EmailField(source='student.email', read_only=True)
    enrolled_at = serializers.DateTimeField(read_only=True)

    class Meta:
        model = Enrollment
        fields = ['student_id', 'display_name', 'email', 'enrolled_at']
