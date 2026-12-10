from rest_framework import status
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.permissions import IsStudent
from .models import PersonalizedExercise
from .serializers import ExerciseSerializer, ExerciseCompleteSerializer


class MyExercisesView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        exercises = PersonalizedExercise.objects.filter(
            student=request.user,
            status=PersonalizedExercise.Status.PENDING,
        ).order_by('error_category', 'created_at')
        return Response(ExerciseSerializer(exercises, many=True).data)


class CompleteExerciseView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request, exercise_id):
        try:
            exercise = PersonalizedExercise.objects.get(pk=exercise_id)
        except PersonalizedExercise.DoesNotExist:
            raise NotFound('Exercise not found.')

        if exercise.student != request.user:
            raise PermissionDenied('Access forbidden.')

        serializer = ExerciseCompleteSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)

        student_answer = serializer.validated_data['student_answer']
        is_correct = student_answer.strip().lower() == exercise.correct_answer.strip().lower()

        if is_correct:
            exercise.result = PersonalizedExercise.Result.CORRECT
            exercise.status = PersonalizedExercise.Status.COMPLETED
        else:
            exercise.result = PersonalizedExercise.Result.INCORRECT
            # Keep pending

        exercise.save(update_fields=['result', 'status'])

        # Check replenishment after correct answer
        if is_correct:
            _check_replenishment(request.user, exercise.error_category, exercise.proficiency_band)

        return Response({
            'id': str(exercise.id),
            'is_correct': is_correct,
            'correct_answer': exercise.correct_answer,
            'status': exercise.status,
            'result': exercise.result,
        })


def _check_replenishment(student, category, proficiency_band):
    """After completing all pending exercises for a category, check if more are needed."""
    pending_count = PersonalizedExercise.objects.filter(
        student=student,
        error_category=category,
        status=PersonalizedExercise.Status.PENDING,
    ).count()

    if pending_count > 0:
        return  # Still exercises remaining

    # Calculate error percentage for this category
    total_in_category = PersonalizedExercise.objects.filter(
        student=student, error_category=category
    ).count()
    incorrect_in_category = PersonalizedExercise.objects.filter(
        student=student, error_category=category, result=PersonalizedExercise.Result.INCORRECT
    ).count()

    if total_in_category == 0:
        return

    error_pct = incorrect_in_category / total_in_category * 100

    if error_pct >= 20:
        # Regenerate same category
        target_category = category
    else:
        # Find next highest category
        target_category = _find_next_category(student, category)
        if target_category is None:
            return

    # Generate new exercises via AI
    from analysis.error_analyzer_client import _fetch_exercises_from_ai
    exercises_data = _fetch_exercises_from_ai(target_category, proficiency_band, count=5)
    for ex in exercises_data:
        PersonalizedExercise.objects.create(
            student=student,
            error_category=target_category,
            proficiency_band=proficiency_band,
            prompt=ex['prompt'],
            correct_answer=ex['correct_answer'],
            options=ex.get('options'),
            status=PersonalizedExercise.Status.PENDING,
        )

    # Notify student
    from notifications.models import Notification
    Notification.objects.create(
        user=student,
        notification_type=Notification.NotificationType.EXERCISES_READY,
        message=f'New exercises ready for {target_category}.',
    )


def _find_next_category(student, current_category):
    """Find the error category with the next highest error rate (excluding current)."""
    from analysis.models import ErrorReport
    categories = ['Grammar', 'Vocabulary', 'Conjugation', 'Spelling']
    remaining = [c for c in categories if c != current_category]

    # Get latest error report for the student
    latest_report = ErrorReport.objects.filter(
        student=student,
        analysis_status='complete',
    ).order_by('-created_at').first()

    if latest_report is None:
        return None

    pcts = latest_report.get_percentages()
    # Find highest among remaining categories
    best = max(remaining, key=lambda c: pcts.get(c.lower(), 0.0), default=None)
    return best
