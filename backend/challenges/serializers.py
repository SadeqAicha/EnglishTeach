from rest_framework import serializers
from .models import Challenge, ChallengeParticipant, ChallengeAnswer
from quizzes.models import Quiz, Question


class ParticipantSerializer(serializers.ModelSerializer):
    student_name  = serializers.CharField(source='student.display_name')
    student_id    = serializers.UUIDField(source='student.id')
    correct_count = serializers.SerializerMethodField()

    class Meta:
        model = ChallengeParticipant
        fields = [
            'id', 'student_id', 'student_name', 'score', 'correct_count',
            'current_question_index', 'joined_at', 'finished_at',
        ]

    def get_correct_count(self, obj):
        return ChallengeAnswer.objects.filter(
            challenge_id=obj.challenge_id,
            player_id=obj.student_id,
            is_correct=True,
        ).count()


class ChallengeListSerializer(serializers.ModelSerializer):
    teacher_name            = serializers.CharField(source='teacher.display_name')
    quiz_id                 = serializers.UUIDField(source='quiz.id')
    quiz_title              = serializers.CharField(source='quiz.title')
    quiz_level              = serializers.CharField(source='quiz.level')
    quiz_question_type      = serializers.CharField(source='quiz.question_type')
    quiz_time_limit_seconds = serializers.IntegerField(source='quiz.time_limit_seconds', allow_null=True)
    question_count          = serializers.SerializerMethodField()
    class_id                = serializers.UUIDField(source='target_class.id')
    class_name              = serializers.CharField(source='target_class.name')
    participants            = ParticipantSerializer(many=True, read_only=True)
    participant_count       = serializers.SerializerMethodField()
    avg_score_pct           = serializers.SerializerMethodField()
    question_insights       = serializers.SerializerMethodField()

    class Meta:
        model = Challenge
        fields = [
            'id', 'status',
            'teacher_name', 'quiz_id', 'quiz_title', 'quiz_level',
            'quiz_question_type', 'quiz_time_limit_seconds', 'question_count',
            'class_id', 'class_name', 'duration_minutes',
            'participant_count', 'participants', 'avg_score_pct', 'question_insights',
            'created_at', 'started_at', 'finished_at',
        ]

    def get_participant_count(self, obj):
        return obj.participants.count()

    def get_question_count(self, obj):
        return obj.quiz.questions.count()

    def get_avg_score_pct(self, obj):
        q_count = obj.quiz.questions.count()
        p_count = obj.participants.count()
        if q_count == 0 or p_count == 0:
            return 0
        correct = ChallengeAnswer.objects.filter(
            challenge=obj, is_correct=True
        ).count()
        return round((correct / (q_count * p_count)) * 100)

    def get_question_insights(self, obj):
        if obj.status != Challenge.Status.FINISHED:
            return []
        questions = list(Question.objects.filter(quiz=obj.quiz).order_by('id'))
        answers = ChallengeAnswer.objects.filter(challenge=obj)
        by_q = {}
        for a in answers:
            qid = str(a.question_id)
            if qid not in by_q:
                by_q[qid] = [0, 0]
            by_q[qid][1] += 1
            if a.is_correct:
                by_q[qid][0] += 1
        insights = []
        for idx, q in enumerate(questions):
            c, t = by_q.get(str(q.id), [0, 0])
            pct = round((c / t) * 100) if t > 0 else 0
            insights.append({
                'label':          f'Q{idx + 1}',
                'pct':            pct,
                'prompt':         q.prompt,
                'correct_answer': q.correct_answer,
                'correct_count':  c,
                'total_count':    t,
            })
        return insights


class ChallengeCreateSerializer(serializers.Serializer):
    quiz_id          = serializers.UUIDField()
    class_id         = serializers.UUIDField()
    duration_minutes = serializers.IntegerField(min_value=1, max_value=60, default=10)

    def validate_quiz_id(self, value):
        try:
            quiz = Quiz.objects.get(pk=value)
        except Quiz.DoesNotExist:
            raise serializers.ValidationError('Quiz not found.')
        if not quiz.questions.exists():
            raise serializers.ValidationError('This quiz has no questions.')
        return quiz

    def validate(self, data):
        from classes.models import Class
        try:
            target_class = Class.objects.get(pk=data['class_id'])
        except Class.DoesNotExist:
            raise serializers.ValidationError({'class_id': 'Class not found.'})
        data['target_class'] = target_class
        return data
