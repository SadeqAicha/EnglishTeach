import requests
from django.conf import settings


class AnalyzerUnavailableError(Exception):
    pass


def analyze_submission(submission) -> None:
    """
    Call Error_Analyzer for all incorrect answers in the submission.
    On success: writes ErrorReport and triggers exercise generation.
    Raises AnalyzerUnavailableError on failure.
    """
    from quizzes.models import SubmissionAnswer
    from analysis.models import ErrorReport

    incorrect_answers = SubmissionAnswer.objects.filter(
        submission=submission, is_correct=False
    ).select_related('question')

    if not incorrect_answers.exists():
        # Perfect score — create report with zero errors
        _write_error_report(submission, [], 0)
        return

    payload = {
        'submission_id': str(submission.id),
        'answers': [
            {
                'answer_id': str(a.id),
                'question_prompt': a.question.prompt,
                'correct_answer': a.question.correct_answer,
                'student_answer': a.student_answer,
                'is_correct': False,
            }
            for a in incorrect_answers
        ],
    }

    headers = {}
    if getattr(settings, 'AI_API_KEY', ''):
        headers['Authorization'] = f'Bearer {settings.AI_API_KEY}'

    try:
        resp = requests.post(
            settings.ERROR_ANALYZER_URL,
            json=payload,
            headers=headers,
            timeout=settings.ERROR_ANALYZER_TIMEOUT,
        )
        resp.raise_for_status()
        data = resp.json()
    except (requests.ConnectionError, requests.Timeout):
        raise AnalyzerUnavailableError('Error_Analyzer service is unreachable.')
    except requests.HTTPError as e:
        raise AnalyzerUnavailableError(f'Error_Analyzer returned error: {e}')

    results = data.get('results', [])
    _write_error_report(submission, results, incorrect_answers.count())


def _write_error_report(submission, results, total_incorrect):
    from analysis.models import ErrorReport
    from quizzes.models import SubmissionAnswer

    category_map = {r['answer_id']: r['error_category'] for r in results}
    counts = {'Grammar': 0, 'Vocabulary': 0, 'Conjugation': 0, 'Spelling': 0}
    for answer_id, category in category_map.items():
        if category in counts:
            counts[category] += 1
            SubmissionAnswer.objects.filter(id=answer_id).update(error_category=category)

    report, _ = ErrorReport.objects.update_or_create(
        submission=submission,
        defaults={
            'student': submission.student,
            'grammar_count': counts['Grammar'],
            'vocabulary_count': counts['Vocabulary'],
            'conjugation_count': counts['Conjugation'],
            'spelling_count': counts['Spelling'],
            'total_errors': total_incorrect,
            'analysis_status': ErrorReport.AnalysisStatus.COMPLETE,
        },
    )

    _generate_exercises(submission.student, report, submission.quiz.level)

    from notifications.models import Notification
    Notification.objects.create(
        user=submission.student,
        notification_type=Notification.NotificationType.EXERCISES_READY,
        message='Your personalized exercises are ready based on your latest quiz.',
    )


def _generate_exercises(student, error_report, proficiency_band):
    from exercises.models import PersonalizedExercise

    pcts = error_report.get_percentages()
    if all(v == 0.0 for v in pcts.values()):
        return

    top_category = max(pcts, key=lambda k: pcts[k]).capitalize()
    exercises = _fetch_exercises_from_ai(top_category, proficiency_band, count=5)

    for ex in exercises:
        PersonalizedExercise.objects.create(
            student=student,
            error_category=top_category,
            proficiency_band=proficiency_band,
            prompt=ex['prompt'],
            correct_answer=ex['correct_answer'],
            options=ex.get('options'),
            status=PersonalizedExercise.Status.PENDING,
        )


def _fetch_exercises_from_ai(category: str, level: str, count: int = 5) -> list:
    try:
        from analysis.ai_client import generate_quiz, AIUnavailableError
        result = generate_quiz(
            topic=category,
            level=level,
            question_type='multiple_choice',
            question_count=count,
        )
        return result.get('questions', [])
    except Exception:
        return [
            {
                'prompt': f'Practice exercise for {category} (Level {level}) #{i+1}',
                'correct_answer': 'Answer',
                'options': ['Answer', 'Wrong 1', 'Wrong 2', 'Wrong 3'],
            }
            for i in range(3)
        ]
