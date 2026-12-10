from django.utils import timezone
from rest_framework import status
from rest_framework.permissions import AllowAny, IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from .models import User, RefreshToken
from .serializers import (
    RegisterSerializer,
    LoginSerializer,
    TokenRefreshSerializer,
    UserSerializer,
    issue_tokens,
    hash_token,
)


class RegisterView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = RegisterSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.save()
        return Response(
            {
                'user_id': str(user.id),
                'email': user.email,
                'display_name': user.display_name,
                'role': user.role,
            },
            status=status.HTTP_201_CREATED,
        )


class LoginView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = LoginSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        user = serializer.validated_data['user']
        access_token, refresh_token = issue_tokens(user)
        return Response(
            {'access_token': access_token, 'refresh_token': refresh_token},
            status=status.HTTP_200_OK,
        )


class TokenRefreshView(APIView):
    permission_classes = [AllowAny]

    def post(self, request):
        serializer = TokenRefreshSerializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        token_obj = serializer.context['token_obj']
        user = token_obj.user
        token_obj.delete()
        access_token, refresh_token = issue_tokens(user)
        return Response(
            {'access_token': access_token, 'refresh_token': refresh_token},
            status=status.HTTP_200_OK,
        )


class AccountDeleteView(APIView):
    permission_classes = [IsAuthenticated]

    def delete(self, request):
        user = request.user
        user.is_deleted = True
        user.is_active = False
        user.deleted_at = timezone.now()
        user.save(update_fields=['is_deleted', 'is_active', 'deleted_at'])
        RefreshToken.objects.filter(user=user).delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


def _user_payload(user):
    from teachenglish.cover_utils import get_cover_url
    return {
        'user_id': str(user.id),
        'email': user.email,
        'display_name': user.display_name,
        'role': user.role,
        'avatar': get_cover_url(user, 'avatar'),
        'created_at': user.created_at.isoformat() if user.created_at else None,
    }


class MeView(APIView):
    """Return or update the authenticated user's profile."""
    permission_classes = [IsAuthenticated]

    def get(self, request):
        return Response(_user_payload(request.user))

    def patch(self, request):
        user = request.user
        display_name = (request.data.get('display_name') or '').strip()
        if len(display_name) < 2:
            return Response(
                {'detail': 'Display name must be at least 2 characters.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        user.display_name = display_name[:100]
        user.save(update_fields=['display_name'])
        return Response(_user_payload(user))


class AvatarView(APIView):
    """POST /auth/avatar/ (upload/replace) or DELETE /auth/avatar/ (remove)."""
    permission_classes = [IsAuthenticated]

    def post(self, request):
        from teachenglish.cover_utils import (
            validate_cover_file,
            delete_old_cover,
            get_cover_url,
        )

        user = request.user
        uploaded_file = request.FILES.get('file') or request.FILES.get('avatar')
        validate_cover_file(uploaded_file)
        delete_old_cover(user, 'avatar')

        ext = uploaded_file.name.rsplit('.', 1)[-1].lower() if '.' in uploaded_file.name else 'jpg'
        uploaded_file.name = f'{user.pk}.{ext}'
        user.avatar = uploaded_file
        user.save(update_fields=['avatar'])
        return Response({'avatar': get_cover_url(user, 'avatar')}, status=status.HTTP_200_OK)

    def delete(self, request):
        from teachenglish.cover_utils import delete_old_cover

        user = request.user
        delete_old_cover(user, 'avatar')
        user.avatar = None
        user.save(update_fields=['avatar'])
        return Response({'avatar': None}, status=status.HTTP_200_OK)


class ChangePasswordView(APIView):
    """POST /auth/change-password/ { old_password, new_password }"""
    permission_classes = [IsAuthenticated]

    def post(self, request):
        from django.contrib.auth.password_validation import validate_password
        from django.core.exceptions import ValidationError

        user = request.user
        old_pw = request.data.get('old_password') or ''
        new_pw = request.data.get('new_password') or ''

        if not user.check_password(old_pw):
            return Response(
                {'detail': 'Current password is incorrect.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if len(new_pw) < 6:
            return Response(
                {'detail': 'New password must be at least 6 characters.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        try:
            validate_password(new_pw, user=user)
        except ValidationError as e:
            return Response(
                {'detail': ' '.join(e.messages)},
                status=status.HTTP_400_BAD_REQUEST,
            )
        user.set_password(new_pw)
        user.save(update_fields=['password'])
        return Response({'detail': 'Password updated successfully.'})


class ProfileStatsView(APIView):
    """GET /auth/stats/ — Role-aware profile statistics."""
    permission_classes = [IsAuthenticated]

    def get(self, request):
        from django.db.models import Avg, Max
        from classes.models import Class, Enrollment
        from quizzes.models import Quiz, Submission
        from content.models import Lesson, Comment
        from challenges.models import Challenge, ChallengeParticipant

        user = request.user
        comments_count = Comment.objects.filter(author=user).count()

        if user.role == 'Teacher':
            classes = Class.objects.filter(teacher=user)
            students_count = Enrollment.objects.filter(
                enrolled_class__in=classes
            ).values('student_id').distinct().count()
            return Response({
                'role': 'Teacher',
                'classes_count': classes.count(),
                'students_count': students_count,
                'lessons_count': Lesson.objects.filter(teacher=user).count(),
                'quizzes_count': Quiz.objects.filter(created_by=user).count(),
                'challenges_count': Challenge.objects.filter(teacher=user).count(),
                'comments_count': comments_count,
                'created_at': user.created_at.isoformat() if user.created_at else None,
            })

        classes_count = Enrollment.objects.filter(student=user).count()
        subs = Submission.objects.filter(student=user)
        agg = subs.aggregate(avg=Avg('score'), best=Max('score'))
        avg_score = agg['avg']
        best_score = agg['best']
        return Response({
            'role': 'Student',
            'classes_count': classes_count,
            'quizzes_completed': subs.count(),
            'avg_score_pct': round(avg_score) if avg_score is not None else None,
            'best_score_pct': round(best_score) if best_score is not None else None,
            'challenges_played': ChallengeParticipant.objects.filter(student=user).count(),
            'comments_count': comments_count,
            'created_at': user.created_at.isoformat() if user.created_at else None,
        })
