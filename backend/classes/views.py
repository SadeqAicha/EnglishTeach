from rest_framework import status
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from accounts.permissions import IsTeacher, IsStudent
from teachenglish.cover_utils import save_cover_upload, remove_cover
from .models import Class, Enrollment
from .serializers import ClassSerializer, ClassCreateSerializer, EnrollmentSerializer, ClassStudentSerializer


def get_student_or_404(cls, student_id):
    try:
        return Enrollment.objects.select_related('student').get(
            enrolled_class=cls, student_id=student_id,
        )
    except Enrollment.DoesNotExist:
        raise NotFound('Student not found in this class.')


def get_class_or_404(pk):
    try:
        return Class.objects.get(pk=pk)
    except Class.DoesNotExist:
        raise NotFound('Class not found.')


def require_teacher_owns(cls, user):
    if cls.teacher != user:
        raise PermissionDenied('You do not own this class.')


# ── Teacher class CRUD ──────────────────────────────────────────────────────

class ClassListCreateView(APIView):
    permission_classes = [IsAuthenticated, IsTeacher]

    def get(self, request):
        classes = Class.objects.filter(teacher=request.user).prefetch_related('enrollments')
        serializer = ClassSerializer(classes, many=True)
        return Response(serializer.data)

    def post(self, request):
        serializer = ClassCreateSerializer(data=request.data, context={'request': request})
        serializer.is_valid(raise_exception=True)
        cls = serializer.save()
        return Response(
            {'id': str(cls.id), 'name': cls.name, 'class_code': cls.class_code},
            status=status.HTTP_201_CREATED,
        )


class ClassDetailView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, pk):
        cls = get_class_or_404(pk)
        # Teachers must own the class; students must be enrolled
        if request.user.role == 'Teacher':
            require_teacher_owns(cls, request.user)
        else:
            if not Enrollment.objects.filter(student=request.user, enrolled_class=cls).exists():
                raise PermissionDenied('Access forbidden.')
        serializer = ClassSerializer(cls)
        return Response(serializer.data)

    def put(self, request, pk):
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        serializer = ClassCreateSerializer(cls, data=request.data, context={'request': request})
        serializer.is_valid(raise_exception=True)
        cls = serializer.save()
        return Response({'id': str(cls.id), 'name': cls.name, 'class_code': cls.class_code})

    def delete(self, request, pk):
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        cls.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class ClassCoverView(APIView):
    permission_classes = [IsAuthenticated, IsTeacher]

    def post(self, request, pk):
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        return save_cover_upload(cls, request)

    def delete(self, request, pk):
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        return remove_cover(cls)


# ── Student enrollment ──────────────────────────────────────────────────────

class MyClassesView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request):
        if request.user.role != 'Student':
            from rest_framework.exceptions import PermissionDenied
            raise PermissionDenied('Only students can list enrolled classes.')
        enrollments = Enrollment.objects.filter(student=request.user).select_related(
            'enrolled_class', 'enrolled_class__teacher'
        )
        serializer = EnrollmentSerializer(enrollments, many=True)
        return Response(serializer.data)


class LeaveClassView(APIView):
    permission_classes = [IsAuthenticated]

    def delete(self, request, class_id):
        if request.user.role != 'Student':
            from rest_framework.exceptions import PermissionDenied
            raise PermissionDenied('Only students can leave classes.')
        try:
            enrollment = Enrollment.objects.get(student=request.user, enrolled_class_id=class_id)
        except Enrollment.DoesNotExist:
            return Response(
                {'detail': 'You are not a member of this class.'},
                status=status.HTTP_400_BAD_REQUEST,
            )
        enrollment.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


class JoinClassView(APIView):
    permission_classes = [IsAuthenticated]

    def post(self, request):
        if request.user.role != 'Student':
            from rest_framework.exceptions import PermissionDenied
            raise PermissionDenied('Only students can join classes.')
        class_code = request.data.get('class_code', '').strip().upper()
        try:
            cls = Class.objects.get(class_code=class_code)
        except Class.DoesNotExist:
            return Response({'class_code': ['Invalid class code.']}, status=status.HTTP_400_BAD_REQUEST)

        if Enrollment.objects.filter(student=request.user, enrolled_class=cls).exists():
            return Response({'detail': 'Already a member of this class.'}, status=status.HTTP_409_CONFLICT)

        Enrollment.objects.create(student=request.user, enrolled_class=cls)
        return Response(
            {
                'class_id': str(cls.id),
                'class_name': cls.name,
                'teacher_display_name': cls.teacher.display_name,
            },
            status=status.HTTP_201_CREATED,
        )


# ── Teacher: list students in a class ──────────────────────────────────────

class ClassStudentsView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, pk):
        cls = get_class_or_404(pk)
        if request.user.role == 'Teacher':
            require_teacher_owns(cls, request.user)
        elif not Enrollment.objects.filter(enrolled_class=cls, student=request.user).exists():
            from rest_framework.exceptions import PermissionDenied
            raise PermissionDenied('You are not enrolled in this class.')
        enrollments = (
            Enrollment.objects.filter(enrolled_class=cls)
            .select_related('student')
            .order_by('student__display_name')
        )
        serializer = ClassStudentSerializer(enrollments, many=True)
        return Response(serializer.data)

    def delete(self, request, pk):
        """Remove a student from the class (teacher only)."""
        if request.user.role != 'Teacher':
            from rest_framework.exceptions import PermissionDenied
            raise PermissionDenied('Only teachers can remove students.')
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        student_id = request.data.get('student_id')
        if not student_id:
            return Response({'detail': 'student_id is required.'}, status=status.HTTP_400_BAD_REQUEST)
        try:
            enrollment = Enrollment.objects.get(enrolled_class=cls, student_id=student_id)
        except Enrollment.DoesNotExist:
            return Response({'detail': 'Student not found in this class.'}, status=status.HTTP_404_NOT_FOUND)
        enrollment.delete()
        return Response(status=status.HTTP_204_NO_CONTENT)


# ── Teacher: individual student detail ──────────────────────────────────────

class StudentDetailView(APIView):
    permission_classes = [IsAuthenticated, IsTeacher]

    def get(self, request, pk, student_id):
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        enrollment = get_student_or_404(cls, student_id)
        serializer = ClassStudentSerializer(enrollment)
        return Response(serializer.data)


# ── Teacher: student submissions for a class ─────────────────────────────────

class StudentSubmissionsView(APIView):
    permission_classes = [IsAuthenticated, IsTeacher]

    def get(self, request, pk, student_id):
        cls = get_class_or_404(pk)
        require_teacher_owns(cls, request.user)
        get_student_or_404(cls, student_id)  # validates enrollment

        from quizzes.models import Submission

        submissions = (
            Submission.objects
            .filter(quiz__enrolled_class=cls, student_id=student_id)
            .select_related('quiz')
            .order_by('-submitted_at')
        )

        data = []
        for s in submissions:
            total_questions = s.quiz.questions.count()
            data.append({
                'id': str(s.id),
                'quiz_title': s.quiz.title,
                'score': float(s.score),
                'total_points': total_questions,
                'submitted_at': s.submitted_at.isoformat(),
            })
        return Response(data)
