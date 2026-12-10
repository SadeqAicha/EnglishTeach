from decimal import Decimal
from django.db import transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.permissions import IsTeacher, IsStudent
from classes.models import Class, Enrollment
from notifications.models import Notification
from teachenglish.cover_utils import get_cover_url, save_cover_upload, remove_cover
from .models import Quiz, Question, Submission, SubmissionAnswer
from .serializers import (
    QuizListSerializer,
    QuizDetailSerializer,
    QuizCreateSerializer,
    QuizGenerateSerializer,
    SubmissionCreateSerializer,
    SubmissionReviewSerializer,
    QuizResultItemSerializer,
)


def get_class_or_404(class_id):
    try:
        return Class.objects.get(pk=class_id)
    except Class.DoesNotExist:
        raise NotFound('Class not found.')


def get_quiz_or_404(quiz_id):
    try:
        return Quiz.objects.get(pk=quiz_id)
    except Quiz.DoesNotExist:
        raise NotFound('Quiz not found.')


def require_teacher_owns_class(cls, user):
    if cls.teacher != user:
        raise PermissionDenied('Access forbidden.')


def is_enrolled(student, cls):
    return Enrollment.objects.filter(student=student, enrolled_class=cls).exists()


def is_enrolled_with_teacher(student, teacher):
    if teacher is None:
        return False
    return Enrollment.objects.filter(student=student, enrolled_class__teacher=teacher).exists()


def require_quiz_teacher(quiz, user):
    if quiz.created_by == user:
        return
    cls = quiz.enrolled_class
    if cls is not None and cls.teacher == user:
        return
    if quiz.target_classes.filter(teacher=user).exists():
        return
    raise PermissionDenied('Access forbidden.')


def require_quiz_student(quiz, user):
    if quiz.audience_all or (quiz.enrolled_class_id is None and not quiz.target_classes.exists()):
        if not is_enrolled_with_teacher(user, quiz.created_by):
            raise PermissionDenied('Access forbidden.')
        return
    target_ids = list(quiz.target_classes.values_list('id', flat=True))
    if quiz.enrolled_class_id and quiz.enrolled_class_id not in target_ids:
        target_ids.append(quiz.enrolled_class_id)
    if not Enrollment.objects.filter(student=user, enrolled_class_id__in=target_ids).exists():
        raise PermissionDenied('Access forbidden.')


def _apply_quiz_audience(quiz, user, data):
    """Apply audience_all / class_ids / class_id to quiz if present in data."""
    has_audience_all = 'audience_all' in data
    has_class_ids = 'class_ids' in data
    has_class_id = 'class_id' in data
    if not (has_audience_all or has_class_ids or has_class_id):
        return

    if data.get('audience_all') is True:
        quiz.audience_all = True
        quiz.enrolled_class = None
        quiz.save(update_fields=['audience_all', 'enrolled_class'])
        quiz.target_classes.clear()
        return

    if has_class_ids:
        raw_ids = [str(cid) for cid in (data.get('class_ids') or []) if cid]
        classes = list(Class.objects.filter(id__in=raw_ids, teacher=user))
        if len(classes) != len(set(raw_ids)):
            raise PermissionDenied('Access forbidden.')
        quiz.audience_all = len(classes) == 0 and bool(data.get('audience_all', False))
        quiz.enrolled_class = classes[0] if len(classes) == 1 else None
        quiz.save(update_fields=['audience_all', 'enrolled_class'])
        quiz.target_classes.set(classes)
        return

    cid = data.get('class_id')
    if cid in (None, ''):
        quiz.audience_all = True
        quiz.enrolled_class = None
        quiz.save(update_fields=['audience_all', 'enrolled_class'])
        quiz.target_classes.clear()
    else:
        cls = get_class_or_404(cid)
        require_teacher_owns_class(cls, user)
        quiz.audience_all = False
        quiz.enrolled_class = cls
        quiz.save(update_fields=['audience_all', 'enrolled_class'])
        quiz.target_classes.set([cls])


def require_quiz_access(quiz, user):
    if user.role == 'Teacher':
        require_quiz_teacher(quiz, user)
    else:
        require_quiz_student(quiz, user)


class SubmissionDetailView(APIView):
    """Returns basic submission info (score, quiz title) for the result screen."""
    permission_classes = [IsAuthenticated]

    def get(self, request, submission_id):
        try:
            submission = Submission.objects.select_related('quiz').get(pk=submission_id)
        except Submission.DoesNotExist:
            raise NotFound('Submission not found.')
        if submission.student != request.user:
            raise PermissionDenied('Access forbidden.')
        return Response({
            'submission_id': str(submission.id),
            'score': float(submission.score),
            'quiz_id': str(submission.quiz.id),
            'quiz_title': submission.quiz.title,
            'submitted_at': submission.submitted_at,
        })


# ── AI Quiz Generation ────────────────────────────────────────────────────────

class QuizGenerateView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        from analysis.ai_client import AIUnavailableError, generate_quiz as ai_generate

        serializer = QuizGenerateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        try:
            result = ai_generate(
                topic=data['topic'],
                level=data['level'],
                question_type=data['question_type'],
                question_count=data['question_count'],
            )
        except AIUnavailableError:
            return Response(
                {'detail': 'Quiz generation service unavailable. You may create the quiz manually.'},
                status=status.HTTP_503_SERVICE_UNAVAILABLE,
            )

        # Persist draft quiz
        with transaction.atomic():
            quiz = Quiz.objects.create(
                title=data['topic'],
                topic=data['topic'],
                level=data['level'],
                question_type=data['question_type'],
                created_by=request.user,
            )
            _apply_quiz_audience(quiz, request.user, request.data)

            questions_data = result.get('questions', [])
            for q in questions_data:
                Question.objects.create(
                    quiz=quiz,
                    prompt=q['prompt'],
                    correct_answer=q['correct_answer'],
                    options=q.get('options'),
                    question_type=data['question_type'],
                )

        response_data = {
            'quiz_id': str(quiz.id),
            'title': quiz.title,
            'questions': [
                {
                    'id': str(q.id),
                    'prompt': q.prompt,
                    'correct_answer': q.correct_answer,
                    'options': q.options,
                    'question_type': q.question_type,
                }
                for q in quiz.questions.all()
            ],
        }
        if 'warning' in result:
            response_data['warning'] = result['warning']

        return Response(response_data, status=status.HTTP_201_CREATED)


def _create_draft_quiz_without_class(user, data):
    # Temporary: class_id assigned when published
    return Quiz.objects.create(
        title=f'Draft: {data["topic"]}',
        topic=data['topic'],
        level=data['level'],
        question_type=data['question_type'],
        created_by=user,
        enrolled_class_id=None,
    )


# ── Class Quizzes CRUD ────────────────────────────────────────────────────────

class ClassQuizListCreateView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, class_id):
        from django.db.models import Q
        cls = get_class_or_404(class_id)
        audience_q = (
            Q(enrolled_class=cls)
            | Q(target_classes=cls)
            | Q(audience_all=True, created_by=cls.teacher)
            | Q(enrolled_class__isnull=True, target_classes__isnull=True, created_by=cls.teacher)
        )
        if request.user.role == 'Teacher':
            require_teacher_owns_class(cls, request.user)
            quizzes = Quiz.objects.filter(audience_q).distinct()
        else:
            if not is_enrolled(request.user, cls):
                raise PermissionDenied('Access forbidden.')
            now = timezone.now()
            # Include quizzes that are open OR that the student already submitted
            submitted_quiz_ids = Submission.objects.filter(
                student=request.user,
            ).values_list('quiz_id', flat=True)
            quizzes = Quiz.objects.filter(
                audience_q,
                published_at__isnull=False,
            ).filter(
                Q(deadline__isnull=True) | Q(deadline__gt=now) | Q(id__in=submitted_quiz_ids)
            ).distinct()
        return Response(QuizListSerializer(quizzes, many=True, context={'request': request}).data)

    def post(self, request, class_id):
        cls = get_class_or_404(class_id)
        require_teacher_owns_class(cls, request.user)

        serializer = QuizCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        with transaction.atomic():
            quiz = Quiz.objects.create(
                enrolled_class=cls,
                title=data['title'],
                topic=data['topic'],
                level=data['level'],
                question_type=data['question_type'],
                deadline=data.get('deadline'),
                created_by=request.user,
            )
            for q_data in data.get('questions', []):
                Question.objects.create(quiz=quiz, **q_data)

        return Response({'id': str(quiz.id), 'title': quiz.title}, status=status.HTTP_201_CREATED)


def models_deadline_filter(now):
    from django.db.models import Q
    return Q(deadline__isnull=True) | Q(deadline__gt=now)


class QuizDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def _check_access(self, quiz, user):
        require_quiz_access(quiz, user)

    def get(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        self._check_access(quiz, request.user)
        return Response(QuizDetailSerializer(quiz, context={'request': request}).data)

    def patch(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_teacher(quiz, request.user)

        with transaction.atomic():
            if 'title' in request.data:
                quiz.title = request.data['title']
            if 'topic' in request.data:
                quiz.topic = request.data['topic']
            if 'description' in request.data:
                quiz.description = request.data['description'] or ''
            if 'deadline' in request.data:
                quiz.deadline = request.data['deadline']
            if 'time_limit_seconds' in request.data:
                val = request.data['time_limit_seconds']
                quiz.time_limit_seconds = int(val) if val is not None else None
            quiz.save()
            _apply_quiz_audience(quiz, request.user, request.data)

        return Response({'id': str(quiz.id), 'title': quiz.title})

    def put(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_teacher(quiz, request.user)

        with transaction.atomic():
            if 'title' in request.data:
                quiz.title = request.data['title']
            if 'deadline' in request.data:
                quiz.deadline = request.data['deadline']
            if 'time_limit_seconds' in request.data:
                val = request.data['time_limit_seconds']
                quiz.time_limit_seconds = int(val) if val is not None else None
            quiz.save()
            _apply_quiz_audience(quiz, request.user, request.data)
            if 'questions' in request.data:
                quiz.questions.all().delete()
                for q_data in request.data['questions']:
                    Question.objects.create(
                        quiz=quiz,
                        prompt=q_data['prompt'],
                        correct_answer=q_data['correct_answer'],
                        options=q_data.get('options'),
                        question_type=q_data.get('question_type', quiz.question_type),
                    )

        return Response({'id': str(quiz.id), 'title': quiz.title})

    def delete(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        # Allow delete if: creator is this user, OR class teacher is this user
        cls = quiz.enrolled_class
        if quiz.created_by != request.user:
            if cls is None or cls.teacher != request.user:
                raise PermissionDenied('Access forbidden.')
        quiz.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class QuizDuplicateView(APIView):
    """Duplicate a quiz (with its questions) to one or more target classes."""
    permission_classes = [IsAuthenticated]

    def post(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        if quiz.created_by != request.user:
            raise PermissionDenied('Access forbidden.')

        class_ids = request.data.get('class_ids', [])
        if not class_ids:
            return Response(
                {'detail': 'No target classes specified.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        created_ids = []
        with transaction.atomic():
            for cid in class_ids:
                try:
                    cls = Class.objects.get(pk=cid)
                except Class.DoesNotExist:
                    continue
                if cls.teacher != request.user:
                    continue
                new_quiz = Quiz.objects.create(
                    enrolled_class=cls,
                    title=quiz.title,
                    topic=quiz.topic,
                    description=quiz.description,
                    cover_image=quiz.cover_image,
                    level=quiz.level,
                    question_type=quiz.question_type,
                    deadline=quiz.deadline,
                    created_by=request.user,
                    published_at=quiz.published_at,
                )
                for q in quiz.questions.all():
                    Question.objects.create(
                        quiz=new_quiz,
                        prompt=q.prompt,
                        correct_answer=q.correct_answer,
                        options=q.options,
                        question_type=q.question_type,
                    )
                created_ids.append(str(new_quiz.id))

        return Response(
            {'created_quiz_ids': created_ids, 'count': len(created_ids)},
            status=status.HTTP_201_CREATED,
        )


class QuizPublishView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_teacher(quiz, request.user)
        if quiz.published_at is not None:
            return Response({'detail': 'Quiz already published.'}, status=status.HTTP_400_BAD_REQUEST)

        cls = quiz.enrolled_class
        target_ids = list(quiz.target_classes.values_list('id', flat=True))
        with transaction.atomic():
            quiz.published_at = timezone.now()
            quiz.save(update_fields=['published_at'])
            # Notify enrolled students
            if cls is not None and not target_ids:
                student_ids = cls.enrollments.values_list('student_id', flat=True).distinct()
                msg = f'New quiz available in {cls.name}: {quiz.title}'
            elif target_ids and not quiz.audience_all:
                student_ids = (
                    Enrollment.objects
                    .filter(enrolled_class_id__in=target_ids)
                    .values_list('student_id', flat=True)
                    .distinct()
                )
                msg = f'New quiz available: {quiz.title}'
            else:
                student_ids = (
                    Enrollment.objects
                    .filter(enrolled_class__teacher=request.user)
                    .values_list('student_id', flat=True)
                    .distinct()
                )
                msg = f'New quiz available: {quiz.title}'
            Notification.objects.bulk_create([
                Notification(
                    user_id=sid,
                    notification_type=Notification.NotificationType.NEW_QUIZ,
                    message=msg,
                )
                for sid in student_ids
            ])

        return Response({'id': str(quiz.id), 'published_at': quiz.published_at})


class QuizCoverView(APIView):
    permission_classes = [IsAuthenticated]

    def _get_owned_quiz(self, quiz_id, user):
        quiz = get_quiz_or_404(quiz_id)
        cls = quiz.enrolled_class
        is_owner = (quiz.created_by == user) or (cls is not None and cls.teacher == user)
        if not is_owner:
            raise PermissionDenied('Access forbidden.')
        return quiz

    def post(self, request, quiz_id):
        quiz = self._get_owned_quiz(quiz_id, request.user)
        return save_cover_upload(quiz, request)

    def delete(self, request, quiz_id):
        quiz = self._get_owned_quiz(quiz_id, request.user)
        return remove_cover(quiz)


# ── Submissions ───────────────────────────────────────────────────────────────

class SubmitQuizView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_student(quiz, request.user)
        if not quiz.is_published:
            return Response({'detail': 'Quiz is not published.'}, status=status.HTTP_400_BAD_REQUEST)
        if quiz.is_expired:
            return Response({'detail': 'Quiz deadline has passed.'}, status=status.HTTP_400_BAD_REQUEST)
        if Submission.objects.filter(quiz=quiz, student=request.user).exists():
            return Response({'detail': 'Quiz already submitted.'}, status=status.HTTP_409_CONFLICT)

        serializer = SubmissionCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        answers_data = serializer.validated_data['answers']

        questions = {str(q.id): q for q in quiz.questions.all()}
        submitted_ids = {str(a['question_id']) for a in answers_data}
        missing = [qid for qid in questions if qid not in submitted_ids]
        if missing:
            # In timer mode the client may not send all questions — treat as wrong
            # Only block if the quiz has no timer (strict mode)
            if not quiz.time_limit_seconds:
                return Response({'unanswered': missing}, status=status.HTTP_400_BAD_REQUEST)
            # Fill missing answers as empty (counted wrong)
            for qid in missing:
                answers_data.append({'question_id': qid, 'student_answer': '', 'time_spent_seconds': None})

        correct_count = 0
        answer_objects = []
        for a in answers_data:
            q = questions[str(a['question_id'])]
            is_correct = a['student_answer'].strip().lower() == q.correct_answer.strip().lower()
            if is_correct:
                correct_count += 1
            answer_objects.append(SubmissionAnswer(
                question=q,
                student_answer=a['student_answer'],
                is_correct=is_correct,
                time_spent_seconds=a.get('time_spent_seconds'),
            ))

        total = len(questions)
        score = Decimal(str(round(correct_count / total * 100, 2))) if total > 0 else Decimal('0.00')

        with transaction.atomic():
            submission = Submission.objects.create(
                quiz=quiz,
                student=request.user,
                score=score,
            )
            for ao in answer_objects:
                ao.submission = submission
            SubmissionAnswer.objects.bulk_create(answer_objects)

        # Trigger async error analysis
        _trigger_error_analysis(submission)

        return Response(
            {'submission_id': str(submission.id), 'score': float(score)},
            status=status.HTTP_201_CREATED,
        )


def _trigger_error_analysis(submission):
    """Attempt synchronous error analysis; fall back to queue on failure."""
    from analysis.error_analyzer_client import AnalyzerUnavailableError, analyze_submission
    try:
        analyze_submission(submission)
    except (AnalyzerUnavailableError, Exception):
        from analysis.models import AnalysisQueue
        AnalysisQueue.objects.get_or_create(submission=submission)


class MySubmissionView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_student(quiz, request.user)
        try:
            submission = Submission.objects.prefetch_related(
                'answers__question'
            ).get(quiz=quiz, student=request.user)
        except Submission.DoesNotExist:
            raise NotFound('No submission found.')
        return Response(SubmissionReviewSerializer(submission).data)


class QuizResultsView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_teacher(quiz, request.user)
        submissions = (
            Submission.objects
            .filter(quiz=quiz)
            .select_related('student')
            .prefetch_related('answers')
        )
        return Response(QuizResultItemSerializer(submissions, many=True).data)


class QuizLeaderboardView(APIView):
    """Per-quiz leaderboard: ranked by score DESC, then total time ASC."""
    permission_classes = [IsAuthenticated]

    def get(self, request, quiz_id):
        quiz = get_quiz_or_404(quiz_id)
        require_quiz_access(quiz, request.user)

        submissions = (
            Submission.objects
            .filter(quiz=quiz)
            .select_related('student')
            .prefetch_related('answers')
            .order_by('-score', 'submitted_at')
        )

        result = []
        for idx, sub in enumerate(submissions):
            total_time = sum(
                a.time_spent_seconds for a in sub.answers.all()
                if a.time_spent_seconds is not None
            )
            result.append({
                'rank': idx + 1,
                'display_name': sub.student.display_name,
                'score': float(sub.score),
                'total_time_seconds': total_time if total_time > 0 else None,
                'submitted_at': sub.submitted_at,
                'is_me': sub.student == request.user,
            })

        return Response(result)


# ── Leaderboard ───────────────────────────────────────────────────────────────

class LeaderboardView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, class_id):
        cls = get_class_or_404(class_id)
        if request.user.role == 'Teacher':
            if cls.teacher != request.user:
                raise PermissionDenied('Access forbidden.')
        else:
            if not is_enrolled(request.user, cls):
                raise PermissionDenied('Access forbidden.')

        from django.db.models import Avg
        from accounts.models import User as UserModel

        leaderboard = (
            Submission.objects
            .filter(quiz__enrolled_class=cls)
            .values('student_id', 'student__display_name')
            .annotate(average_score=Avg('score'))
            .order_by('-average_score', 'student__display_name')
        )

        result = [
            {
                'rank': idx + 1,
                'display_name': row['student__display_name'],
                'average_score': round(float(row['average_score']), 2),
            }
            for idx, row in enumerate(leaderboard)
        ]
        return Response(result)


# ── All Quizzes (global, no duplication) ──────────────────────────────────────

class AllQuizzesView(APIView):
    """
    Flat list — one entry per quiz, no duplication.
    Teacher : all quizzes they created.
    Student : published quizzes in any class they are enrolled in.
    """
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if request.user.role == 'Teacher':
            quizzes = (
                Quiz.objects
                .filter(created_by=request.user)
                .select_related('enrolled_class')
                .prefetch_related('target_classes')
                .order_by('-created_at')
                .distinct()
            )
        else:
            enrolled_classes = Enrollment.objects.filter(
                student=request.user
            ).select_related('enrolled_class')
            enrolled_ids = [e.enrolled_class_id for e in enrolled_classes]
            teacher_ids = list({e.enrolled_class.teacher_id for e in enrolled_classes})
            from django.utils import timezone as tz
            from django.db.models import Q
            now = tz.now()
            # Include quizzes that are open OR that the student already submitted
            submitted_quiz_ids = Submission.objects.filter(
                student=request.user,
            ).values_list('quiz_id', flat=True)
            quizzes = (
                Quiz.objects
                .filter(
                    Q(enrolled_class_id__in=enrolled_ids) |
                    Q(target_classes__id__in=enrolled_ids) |
                    Q(audience_all=True, created_by_id__in=teacher_ids) |
                    Q(enrolled_class__isnull=True, target_classes__isnull=True, created_by_id__in=teacher_ids),
                    published_at__isnull=False,
                )
                .filter(
                    Q(deadline__isnull=True) | Q(deadline__gt=now) | Q(id__in=submitted_quiz_ids)
                )
                .select_related('enrolled_class')
                .prefetch_related('target_classes')
                .order_by('-published_at')
                .distinct()
            )

        sub_by_quiz = {}
        if request.user.role == 'Student':
            for s in Submission.objects.filter(student=request.user, quiz__in=quizzes).order_by('submitted_at'):
                sub_by_quiz[str(s.quiz_id)] = {
                    'id': str(s.id),
                    'score': float(s.score),
                    'submitted_at': s.submitted_at.isoformat(),
                }

        from .serializers import _get_quiz_audience_classes, _is_quiz_audience_all
        data = []
        for q in quizzes:
            aud_all = _is_quiz_audience_all(q)
            aud_classes = _get_quiz_audience_classes(q)
            if aud_all:
                c_name = ''
                c_id = ''
            elif len(aud_classes) == 1:
                c_name = aud_classes[0].name
                c_id = str(aud_classes[0].id)
            else:
                c_name = f'{len(aud_classes)} classes'
                c_id = ''
            data.append({
                'id':                 str(q.id),
                'title':              q.title,
                'topic':              q.topic,
                'description':        q.description,
                'cover_image':        get_cover_url(q),
                'level':              q.level,
                'question_type':      q.question_type,
                'deadline':           q.deadline.isoformat() if q.deadline else None,
                'published_at':       q.published_at.isoformat() if q.published_at else None,
                'created_at':         q.created_at.isoformat() if q.created_at else None,
                'time_limit_seconds': q.time_limit_seconds,
                'class_name':         c_name,
                'class_id':           c_id,
                'audience_all':       aud_all,
                'audience_ids':       [str(c.id) for c in aud_classes],
                'audience_classes':   [{'id': str(c.id), 'name': c.name} for c in aud_classes],
                'my_submission':      sub_by_quiz.get(str(q.id)),
            })
        return Response(data)

    def post(self, request):
        if request.user.role != 'Teacher':
            raise PermissionDenied('Only teachers can create quizzes.')
        serializer = QuizCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        with transaction.atomic():
            quiz = Quiz.objects.create(
                enrolled_class=None,
                title=data['title'],
                topic=data['topic'],
                level=data['level'],
                question_type=data['question_type'],
                deadline=data.get('deadline'),
                created_by=request.user,
            )
            _apply_quiz_audience(quiz, request.user, request.data)
            for q_data in data.get('questions', []):
                Question.objects.create(quiz=quiz, **q_data)

        return Response({'id': str(quiz.id), 'title': quiz.title}, status=status.HTTP_201_CREATED)
