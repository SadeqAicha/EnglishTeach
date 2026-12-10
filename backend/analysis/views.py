from rest_framework import status
from rest_framework.exceptions import NotFound, PermissionDenied
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from rest_framework.views import APIView

from analysis.models import ErrorReport
from quizzes.models import Submission, Quiz
from classes.models import Class, Enrollment
from accounts.permissions import IsTeacher


def get_submission_or_404(submission_id):
    try:
        return Submission.objects.select_related('quiz__enrolled_class', 'student').get(pk=submission_id)
    except Submission.DoesNotExist:
        raise NotFound('Submission not found.')


class SubmissionErrorReportView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, submission_id):
        submission = get_submission_or_404(submission_id)
        user = request.user

        # Access control
        if user.role == 'Student':
            if submission.student != user:
                raise PermissionDenied('Access forbidden.')
        else:
            cls = submission.quiz.enrolled_class
            if cls is None or cls.teacher != user:
                raise PermissionDenied('Access forbidden.')

        try:
            report = submission.error_report
        except ErrorReport.DoesNotExist:
            return Response({'analysis_status': 'pending'}, status=status.HTTP_202_ACCEPTED)

        if report.analysis_status == ErrorReport.AnalysisStatus.PENDING:
            return Response({'analysis_status': 'pending'}, status=status.HTTP_202_ACCEPTED)

        pcts = report.get_percentages()
        return Response({
            'submission_id': str(submission_id),
            'analysis_status': report.analysis_status,
            'grammar_count': report.grammar_count,
            'grammar_pct': pcts['grammar'],
            'vocabulary_count': report.vocabulary_count,
            'vocabulary_pct': pcts['vocabulary'],
            'conjugation_count': report.conjugation_count,
            'conjugation_pct': pcts['conjugation'],
            'spelling_count': report.spelling_count,
            'spelling_pct': pcts['spelling'],
            'total_errors': report.total_errors,
        })


class ClassErrorReportView(APIView):
    permission_classes = [IsAuthenticated]

    def get(self, request, quiz_id):
        from quizzes.models import Quiz
        from quizzes.serializers import get_top_missed_questions
        try:
            quiz = Quiz.objects.select_related('enrolled_class').get(pk=quiz_id)
        except Quiz.DoesNotExist:
            raise NotFound('Quiz not found.')

        cls = quiz.enrolled_class
        if cls is None or cls.teacher != request.user:
            raise PermissionDenied('Access forbidden.')

        reports = ErrorReport.objects.filter(
            submission__quiz=quiz,
            analysis_status=ErrorReport.AnalysisStatus.COMPLETE,
        )

        total_grammar = sum(r.grammar_count for r in reports)
        total_vocab = sum(r.vocabulary_count for r in reports)
        total_conj = sum(r.conjugation_count for r in reports)
        total_spell = sum(r.spelling_count for r in reports)
        grand_total = total_grammar + total_vocab + total_conj + total_spell

        def pct(count):
            return round(count / grand_total * 100, 1) if grand_total > 0 else 0.0

        return Response({
            'quiz_id': str(quiz_id),
            'submissions_analyzed': reports.count(),
            'grammar_count': total_grammar,
            'grammar_pct': pct(total_grammar),
            'vocabulary_count': total_vocab,
            'vocabulary_pct': pct(total_vocab),
            'conjugation_count': total_conj,
            'conjugation_pct': pct(total_conj),
            'spelling_count': total_spell,
            'spelling_pct': pct(total_spell),
            'top_missed_questions': get_top_missed_questions(quiz, limit=3),
        })


class TeacherOverviewView(APIView):
    """Global, scalable error-analysis dashboard for a teacher."""

    permission_classes = [IsAuthenticated, IsTeacher]

    def get(self, request):
        teacher = request.user
        classes = Class.objects.filter(teacher=teacher)
        class_ids = list(classes.values_list('id', flat=True))

        # ── Base stats ───────────────────────────────────────────
        total_classes = len(class_ids)
        total_students = (
            Enrollment.objects
            .filter(enrolled_class__in=class_ids)
            .values('student').distinct().count()
        )
        quizzes = Quiz.objects.filter(enrolled_class__in=class_ids)
        published_quizzes = quizzes.filter(published_at__isnull=False).count()

        submissions = (
            Submission.objects
            .filter(quiz__enrolled_class__in=class_ids)
            .select_related('quiz__enrolled_class')
        )
        total_submissions = submissions.count()

        # Average score across all submissions
        avg_score = 0.0
        if total_submissions > 0:
            avg_score = round(
                sum(float(s.score) for s in submissions) / total_submissions, 1
            )

        # ── Global error distribution ──────────────────────────
        reports = (
            ErrorReport.objects
            .filter(
                submission__quiz__enrolled_class__in=class_ids,
                analysis_status=ErrorReport.AnalysisStatus.COMPLETE,
            )
        )

        grand_grammar = sum(r.grammar_count for r in reports)
        grand_vocab = sum(r.vocabulary_count for r in reports)
        grand_conj = sum(r.conjugation_count for r in reports)
        grand_spell = sum(r.spelling_count for r in reports)
        grand_total = grand_grammar + grand_vocab + grand_conj + grand_spell

        error_distribution = {
            'total_errors': grand_total,
            'reports_count': reports.count(),
            'Grammar': grand_grammar,
            'Vocabulary': grand_vocab,
            'Conjugation': grand_conj,
            'Spelling': grand_spell,
        }

        # Top weakness globally
        top_weakness = None
        if grand_total > 0:
            cats = {
                'Grammar': grand_grammar,
                'Vocabulary': grand_vocab,
                'Conjugation': grand_conj,
                'Spelling': grand_spell,
            }
            top_weakness = max(cats, key=cats.get)

        # ── Per-class summary (scalable: one row per class) ─────
        class_summaries = []
        for cls in classes:
            cls_reports = ErrorReport.objects.filter(
                submission__quiz__enrolled_class=cls,
                analysis_status=ErrorReport.AnalysisStatus.COMPLETE,
            )
            cls_grammar = sum(r.grammar_count for r in cls_reports)
            cls_vocab = sum(r.vocabulary_count for r in cls_reports)
            cls_conj = sum(r.conjugation_count for r in cls_reports)
            cls_spell = sum(r.spelling_count for r in cls_reports)
            cls_total = cls_grammar + cls_vocab + cls_conj + cls_spell

            cls_student_count = cls.enrollments.count()
            cls_quiz_count = cls.quizzes.count()
            cls_submissions = Submission.objects.filter(quiz__enrolled_class=cls)
            cls_avg = 0.0
            if cls_submissions.exists():
                cls_avg = round(
                    sum(float(s.score) for s in cls_submissions) / cls_submissions.count(), 1
                )

            cls_top_weakness = None
            if cls_total > 0:
                cls_cats = {
                    'Grammar': cls_grammar,
                    'Vocabulary': cls_vocab,
                    'Conjugation': cls_conj,
                    'Spelling': cls_spell,
                }
                cls_top_weakness = max(cls_cats, key=cls_cats.get)

            class_summaries.append({
                'class_id': str(cls.id),
                'class_name': cls.name,
                'class_code': cls.class_code,
                'student_count': cls_student_count,
                'quiz_count': cls_quiz_count,
                'submission_count': cls_submissions.count(),
                'avg_score': cls_avg,
                'total_errors': cls_total,
                'top_weakness': cls_top_weakness,
            })

        # Sort classes by most errors first
        class_summaries.sort(key=lambda x: x['total_errors'], reverse=True)

        return Response({
            'stats': {
                'total_classes': total_classes,
                'total_students': total_students,
                'total_quizzes': quizzes.count(),
                'published_quizzes': published_quizzes,
                'total_submissions': total_submissions,
                'avg_score': avg_score,
            },
            'error_distribution': error_distribution,
            'top_weakness': top_weakness,
            'class_summaries': class_summaries,
        })
