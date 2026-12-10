from asgiref.sync import async_to_sync
from channels.layers import get_channel_layer
from django.utils import timezone
from rest_framework import status
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from notifications.models import Notification
from .models import Challenge, ChallengeParticipant
from .serializers import ChallengeCreateSerializer, ChallengeListSerializer


def _broadcast(challenge_id, event):
    channel_layer = get_channel_layer()
    if channel_layer is not None:
        async_to_sync(channel_layer.group_send)(f'challenge_{challenge_id}', event)


class ChallengeListCreateView(APIView):
    """
    GET  /api/challenges/   — teacher: their challenges | student: challenges for their classes
    POST /api/challenges/   — teacher only: create a challenge
    """
    permission_classes = [IsAuthenticated]

    def get(self, request):
        user = request.user
        if user.role == 'Teacher':
            challenges = (
                Challenge.objects.filter(teacher=user)
                .prefetch_related('participants__student', 'quiz__questions')
                .select_related('quiz', 'target_class', 'teacher')
            )
        else:
            from classes.models import Enrollment
            enrolled_class_ids = Enrollment.objects.filter(
                student=user
            ).values_list('enrolled_class_id', flat=True)
            challenges = (
                Challenge.objects.filter(
                    target_class_id__in=enrolled_class_ids,
                    status__in=[
                        Challenge.Status.PENDING,
                        Challenge.Status.ACTIVE,
                        Challenge.Status.FINISHED,
                    ],
                )
                .prefetch_related('participants__student', 'quiz__questions')
                .select_related('quiz', 'target_class', 'teacher')
            )

        return Response(ChallengeListSerializer(challenges, many=True).data)

    def post(self, request):
        if request.user.role != 'Teacher':
            return Response(
                {'detail': 'Only teachers can create challenges.'},
                status=status.HTTP_403_FORBIDDEN,
            )

        serializer = ChallengeCreateSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        data = serializer.validated_data

        if data['target_class'].teacher_id != request.user.id:
            return Response(
                {'detail': 'You do not own this class.'},
                status=status.HTTP_403_FORBIDDEN,
            )

        challenge = Challenge.objects.create(
            quiz=data['quiz_id'],
            teacher=request.user,
            target_class=data['target_class'],
            duration_minutes=data['duration_minutes'],
            status=Challenge.Status.PENDING,
        )

        # Notify all students in the class
        from classes.models import Enrollment
        student_ids = Enrollment.objects.filter(
            enrolled_class=challenge.target_class
        ).values_list('student_id', flat=True)

        notifications = [
            Notification(
                user_id=sid,
                notification_type='challenge_invite',
                message=f'{request.user.display_name} launched a live challenge: {challenge.quiz.title}',
            )
            for sid in student_ids
        ]
        Notification.objects.bulk_create(notifications)

        return Response(
            ChallengeListSerializer(challenge).data,
            status=status.HTTP_201_CREATED,
        )


class ChallengeDetailView(APIView):
    """GET /api/challenges/<id>/"""
    permission_classes = [IsAuthenticated]

    def get(self, request, challenge_id):
        try:
            challenge = (
                Challenge.objects.prefetch_related('participants__student', 'quiz__questions')
                .select_related('quiz', 'target_class', 'teacher')
                .get(pk=challenge_id)
            )
        except Challenge.DoesNotExist:
            return Response({'detail': 'Not found.'}, status=status.HTTP_404_NOT_FOUND)

        user = request.user
        if user.role == 'Teacher':
            if challenge.teacher != user:
                return Response({'detail': 'Forbidden.'}, status=status.HTTP_403_FORBIDDEN)
        else:
            from classes.models import Enrollment
            if not Enrollment.objects.filter(
                student=user, enrolled_class=challenge.target_class
            ).exists():
                return Response({'detail': 'Forbidden.'}, status=status.HTTP_403_FORBIDDEN)

        return Response(ChallengeListSerializer(challenge).data)


class ChallengeJoinView(APIView):
    """
    POST /api/challenges/<id>/join/
    Student joins a pending or active challenge (stays in lobby if pending).
    """
    permission_classes = [IsAuthenticated]

    def post(self, request, challenge_id):
        if request.user.role != 'Student':
            return Response(
                {'detail': 'Only students can join challenges.'},
                status=status.HTTP_403_FORBIDDEN,
            )

        try:
            challenge = Challenge.objects.select_related('target_class').get(pk=challenge_id)
        except Challenge.DoesNotExist:
            return Response({'detail': 'Challenge not found.'}, status=status.HTTP_404_NOT_FOUND)

        if challenge.status not in [Challenge.Status.PENDING, Challenge.Status.ACTIVE]:
            return Response(
                {'detail': 'This challenge is no longer open.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        from classes.models import Enrollment
        if not Enrollment.objects.filter(
            student=request.user, enrolled_class=challenge.target_class
        ).exists():
            return Response(
                {'detail': 'You are not enrolled in this class.'},
                status=status.HTTP_403_FORBIDDEN,
            )

        ChallengeParticipant.objects.get_or_create(
            challenge=challenge,
            student=request.user,
        )

        return Response({'detail': 'Joined.', 'challenge_id': str(challenge.id)})


class ChallengeCancelView(APIView):
    """
    POST /api/challenges/<id>/cancel/
    Teacher cancels their challenge and notifies connected clients.
    """
    permission_classes = [IsAuthenticated]

    def post(self, request, challenge_id):
        try:
            challenge = Challenge.objects.get(pk=challenge_id, teacher=request.user)
        except Challenge.DoesNotExist:
            return Response({'detail': 'Challenge not found.'}, status=status.HTTP_404_NOT_FOUND)

        if challenge.status == Challenge.Status.FINISHED:
            return Response(
                {'detail': 'Challenge already finished.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        challenge.status = Challenge.Status.CANCELLED
        challenge.finished_at = timezone.now()
        challenge.save(update_fields=['status', 'finished_at'])

        _broadcast(challenge.id, {'type': 'challenge_cancelled_event'})
        return Response({'detail': 'Challenge cancelled.'})


class ChallengeFinishView(APIView):
    """
    POST /api/challenges/<id>/finish/
    Teacher ends an active challenge and broadcasts final standings.
    """
    permission_classes = [IsAuthenticated]

    def post(self, request, challenge_id):
        try:
            challenge = Challenge.objects.get(pk=challenge_id, teacher=request.user)
        except Challenge.DoesNotExist:
            return Response({'detail': 'Challenge not found.'}, status=status.HTTP_404_NOT_FOUND)

        if challenge.status == Challenge.Status.CANCELLED:
            return Response(
                {'detail': 'Challenge was cancelled.'},
                status=status.HTTP_400_BAD_REQUEST,
            )

        if challenge.status != Challenge.Status.FINISHED:
            challenge.status = Challenge.Status.FINISHED
            challenge.finished_at = timezone.now()
            challenge.save(update_fields=['status', 'finished_at'])

        participants = (
            ChallengeParticipant.objects.filter(challenge_id=challenge.id)
            .select_related('student')
            .order_by('-score', 'joined_at')
        )
        standings = [
            {
                'student_id':     str(p.student_id),
                'display_name':   p.student.display_name,
                'score':          p.score,
                'finished':       p.finished_at is not None,
                'question_index': p.current_question_index,
            }
            for p in participants
        ]
        _broadcast(challenge.id, {'type': 'game_over_event', 'participants': standings})
        return Response({'detail': 'Challenge finished.', 'participants': standings})
