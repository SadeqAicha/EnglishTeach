from decimal import Decimal
from django.utils import timezone
from rest_framework import serializers
from teachenglish.cover_utils import get_cover_url
from .models import Quiz, Question, Submission, SubmissionAnswer


class QuestionSerializer(serializers.ModelSerializer):
    class Meta:
        model = Question
        fields = ['id', 'prompt', 'correct_answer', 'options', 'question_type']
        read_only_fields = ['id']


def _get_my_submission(quiz, context):
    request = context.get('request')
    if not request or not request.user.is_authenticated or request.user.role != 'Student':
        return None
    sub = Submission.objects.filter(quiz=quiz, student=request.user).order_by('-submitted_at').first()
    if not sub:
        return None
    return {
        'id': str(sub.id),
        'score': float(sub.score),
        'submitted_at': sub.submitted_at.isoformat(),
    }


def _get_quiz_audience_classes(obj):
    if obj.audience_all:
        return []
    classes = list(obj.target_classes.all())
    if not classes and obj.enrolled_class_id:
        classes = [obj.enrolled_class]
    return classes


def _is_quiz_audience_all(obj):
    if obj.audience_all:
        return True
    return obj.enrolled_class_id is None and not obj.target_classes.exists()


def _get_quiz_student_count(obj):
    from classes.models import Enrollment
    if _is_quiz_audience_all(obj):
        if not obj.created_by_id:
            return 0
        return (
            Enrollment.objects
            .filter(enrolled_class__teacher_id=obj.created_by_id)
            .values('student_id')
            .distinct()
            .count()
        )
    classes = _get_quiz_audience_classes(obj)
    if not classes:
        return 0
    return (
        Enrollment.objects
        .filter(enrolled_class_id__in=[c.id for c in classes])
        .values('student_id')
        .distinct()
        .count()
    )


class QuizListSerializer(serializers.ModelSerializer):
    cover_image = serializers.SerializerMethodField()
    question_count = serializers.SerializerMethodField()
    my_submission = serializers.SerializerMethodField()
    class_id = serializers.SerializerMethodField()
    class_name = serializers.SerializerMethodField()
    audience_all = serializers.SerializerMethodField()
    audience_ids = serializers.SerializerMethodField()
    audience_classes = serializers.SerializerMethodField()

    class Meta:
        model = Quiz
        fields = ['id', 'class_id', 'class_name', 'audience_all', 'audience_ids', 'audience_classes',
                  'title', 'topic', 'description', 'cover_image', 'level', 'question_type',
                  'deadline', 'published_at', 'time_limit_seconds', 'question_count', 'my_submission']

    def get_cover_image(self, obj):
        return get_cover_url(obj)

    def get_question_count(self, obj):
        return obj.questions.count()

    def get_my_submission(self, obj):
        return _get_my_submission(obj, self.context)

    def get_audience_all(self, obj):
        return _is_quiz_audience_all(obj)

    def get_audience_ids(self, obj):
        return [str(c.id) for c in _get_quiz_audience_classes(obj)]

    def get_audience_classes(self, obj):
        return [{'id': str(c.id), 'name': c.name} for c in _get_quiz_audience_classes(obj)]

    def get_class_id(self, obj):
        if _is_quiz_audience_all(obj):
            return None
        classes = _get_quiz_audience_classes(obj)
        return str(classes[0].id) if len(classes) == 1 else None

    def get_class_name(self, obj):
        if _is_quiz_audience_all(obj):
            return None
        classes = _get_quiz_audience_classes(obj)
        if len(classes) == 1:
            return classes[0].name
        if len(classes) > 1:
            return f'{len(classes)} classes'
        return None


def get_top_missed_questions(quiz, limit=3):
    from django.db.models import Count, Q
    rows = (
        SubmissionAnswer.objects
        .filter(submission__quiz=quiz)
        .values('question_id', 'question__prompt', 'question__correct_answer')
        .annotate(
            wrong_count=Count('id', filter=Q(is_correct=False)),
            total_count=Count('id'),
        )
        .filter(wrong_count__gt=0)
        .order_by('-wrong_count', 'question__prompt')[:limit]
    )
    result = []
    for r in rows:
        total = r['total_count'] or 0
        wrong = r['wrong_count'] or 0
        result.append({
            'question_id': str(r['question_id']),
            'prompt': r['question__prompt'] or '',
            'correct_answer': r['question__correct_answer'] or '',
            'wrong_count': wrong,
            'total_count': total,
            'error_pct': round(wrong / total * 100, 1) if total > 0 else 0.0,
        })
    return result


class QuizDetailSerializer(serializers.ModelSerializer):
    questions = QuestionSerializer(many=True, read_only=True)
    cover_image = serializers.SerializerMethodField()
    my_submission = serializers.SerializerMethodField()
    top_missed_questions = serializers.SerializerMethodField()
    class_id = serializers.SerializerMethodField()
    class_name = serializers.SerializerMethodField()
    audience_all = serializers.SerializerMethodField()
    audience_ids = serializers.SerializerMethodField()
    audience_classes = serializers.SerializerMethodField()
    student_count = serializers.SerializerMethodField()

    class Meta:
        model = Quiz
        fields = ['id', 'class_id', 'class_name', 'audience_all', 'audience_ids', 'audience_classes',
                  'student_count', 'title', 'topic', 'description', 'cover_image', 'level',
                  'question_type', 'deadline', 'published_at', 'time_limit_seconds', 'questions',
                  'my_submission', 'top_missed_questions']

    def get_audience_all(self, obj):
        return _is_quiz_audience_all(obj)

    def get_audience_ids(self, obj):
        return [str(c.id) for c in _get_quiz_audience_classes(obj)]

    def get_audience_classes(self, obj):
        return [{'id': str(c.id), 'name': c.name} for c in _get_quiz_audience_classes(obj)]

    def get_class_id(self, obj):
        if _is_quiz_audience_all(obj):
            return None
        classes = _get_quiz_audience_classes(obj)
        return str(classes[0].id) if len(classes) == 1 else None

    def get_class_name(self, obj):
        if _is_quiz_audience_all(obj):
            return None
        classes = _get_quiz_audience_classes(obj)
        if len(classes) == 1:
            return classes[0].name
        if len(classes) > 1:
            return f'{len(classes)} classes'
        return None

    def get_student_count(self, obj):
        return _get_quiz_student_count(obj)

    def get_cover_image(self, obj):
        return get_cover_url(obj)

    def get_my_submission(self, obj):
        return _get_my_submission(obj, self.context)

    def get_top_missed_questions(self, obj):
        request = self.context.get('request')
        if not request or not request.user.is_authenticated or request.user.role != 'Teacher':
            return []
        return get_top_missed_questions(obj, limit=3)


class QuizCreateSerializer(serializers.Serializer):
    title = serializers.CharField(max_length=200)
    topic = serializers.CharField(max_length=200)
    level = serializers.ChoiceField(choices=Quiz.Level.choices)
    question_type = serializers.ChoiceField(choices=Quiz.QuestionType.choices)
    deadline = serializers.DateTimeField(required=False, allow_null=True)
    time_limit_seconds = serializers.IntegerField(required=False, allow_null=True, min_value=5)
    questions = QuestionSerializer(many=True, required=False)


class QuizGenerateSerializer(serializers.Serializer):
    topic = serializers.CharField(max_length=200)
    level = serializers.ChoiceField(choices=Quiz.Level.choices)
    question_type = serializers.ChoiceField(choices=Quiz.QuestionType.choices)
    question_count = serializers.IntegerField(min_value=1, max_value=50)


class AnswerSubmitSerializer(serializers.Serializer):
    question_id = serializers.UUIDField()
    student_answer = serializers.CharField()
    time_spent_seconds = serializers.IntegerField(required=False, allow_null=True, min_value=0)


class SubmissionCreateSerializer(serializers.Serializer):
    answers = AnswerSubmitSerializer(many=True)


class SubmissionAnswerReviewSerializer(serializers.ModelSerializer):
    prompt = serializers.CharField(source='question.prompt')
    correct_answer = serializers.CharField(source='question.correct_answer')

    class Meta:
        model = SubmissionAnswer
        fields = ['question_id', 'prompt', 'student_answer', 'correct_answer', 'is_correct']


class SubmissionReviewSerializer(serializers.ModelSerializer):
    answers = SubmissionAnswerReviewSerializer(many=True, read_only=True)
    score = serializers.FloatField()

    class Meta:
        model = Submission
        fields = ['id', 'score', 'submitted_at', 'answers']


class QuizResultItemSerializer(serializers.ModelSerializer):
    display_name = serializers.CharField(source='student.display_name')
    score = serializers.FloatField()
    total_time_seconds = serializers.SerializerMethodField()

    class Meta:
        model = Submission
        fields = ['student_id', 'display_name', 'score', 'submitted_at', 'total_time_seconds']

    def get_total_time_seconds(self, obj):
        total = sum(
            a.time_spent_seconds for a in obj.answers.all()
            if a.time_spent_seconds is not None
        )
        return total if total > 0 else None
