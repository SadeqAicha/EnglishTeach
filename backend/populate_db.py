"""
Script pour remplir la base de données avec des données de test:
- 1 Teacher
- Des Students
- Des Classes
- Enrollments (étudiants inscrits dans les classes)
- Quizzes + Questions
- Submissions + Answers
- Error Reports
"""
import os
import random
import django
from django.utils import timezone

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'teachenglish.settings')
django.setup()

from accounts.models import User
from classes.models import Class, Enrollment
from quizzes.models import Quiz, Question, Submission, SubmissionAnswer
from analysis.models import ErrorReport
from notifications.models import Notification


def run():
    # --- Teacher ---
    teacher_email = 'teacher@test.com'
    teacher, created = User.objects.get_or_create(
        email=teacher_email,
        defaults={
            'display_name': 'Professeur Test',
            'role': 'Teacher',
        },
    )
    if created:
        teacher.set_password('Test1234!')
        teacher.save()
        print(f'  Teacher créé : {teacher.email}')
    else:
        print(f'  Teacher existant : {teacher.email}')

    # --- Students ---
    students_data = [
        ('student1@test.com', 'Alice Dupont'),
        ('student2@test.com', 'Bob Martin'),
        ('student3@test.com', 'Claire Bernard'),
        ('student4@test.com', 'David Petit'),
        ('student5@test.com', 'Emma Leroy'),
        ('student6@test.com', 'Faith Moreau'),
        ('student7@test.com', 'Gabriel Roux'),
        ('student8@test.com', 'Hugo Fontaine'),
        ('student9@test.com', 'Iris Girard'),
        ('student10@test.com', 'Jack Lefebvre'),
    ]

    students = []
    for email, display_name in students_data:
        student, created = User.objects.get_or_create(
            email=email,
            defaults={
                'display_name': display_name,
                'role': 'Student',
            },
        )
        if created:
            student.set_password('Test1234!')
            student.save()
            print(f'  Student créé : {student.email} ({student.display_name})')
        else:
            print(f'  Student existant : {student.email}')
        students.append(student)

    # --- Classes ---
    classes_data = [
        ('Anglais Débutant A1', 'A1'),
        ('Anglais Intermédiaire B1', 'B1'),
        ('Anglais Avancé C1', 'C1'),
    ]

    classes = []
    for name, level in classes_data:
        cls, created = Class.objects.get_or_create(
            name=name,
            teacher=teacher,
        )
        if created:
            print(f'  Classe créée : {cls.name} ({cls.class_code})')
        else:
            print(f'  Classe existante : {cls.name} ({cls.class_code})')
        classes.append((cls, level))

    # --- Enrollments ---
    distribution = [
        (classes[0], students[0:4]),
        (classes[1], students[4:7]),
        (classes[2], students[7:10]),
    ]

    for (cls, _), cls_students in distribution:
        for student in cls_students:
            enrollment, created = Enrollment.objects.get_or_create(
                student=student,
                enrolled_class=cls,
            )
            if created:
                print(f'  Inscription : {student.display_name} → {cls.name}')
            else:
                print(f'  Inscription existante : {student.display_name} → {cls.name}')

    # --- Quizzes + Questions + Submissions + Error Reports ---
    quiz_data = [
        # (title, topic, level, question_type, class_index)
        ('Present Simple Quiz', 'Present Simple', 'A1', 'multiple_choice', 0),
        ('Articles & Nouns', 'Articles', 'A1', 'fill_in_the_blank', 0),
        ('Past Tense Practice', 'Past Tense', 'B1', 'multiple_choice', 1),
        ('Vocabulary: Travel', 'Travel Vocabulary', 'B1', 'multiple_choice', 1),
        ('Advanced Grammar', 'Conditionals', 'C1', 'true_false', 2),
        ('Irregular Verbs', 'Irregular Verbs', 'C1', 'fill_in_the_blank', 2),
    ]

    # Question banks per quiz — enough variety to produce meaningful error data
    question_banks = [
        # Quiz 0 — Present Simple (A1)
        [
            ('He ___ to school every day.', 'goes', ['go', 'goes', 'going', 'went']),
            ('They ___ football on Sundays.', 'play', ['plays', 'play', 'playing', 'played']),
            ('She ___ like coffee.', 'does not', ['does not', 'do not', 'is not', 'not']),
            ('We ___ TV in the evening.', 'watch', ['watch', 'watches', 'watching', 'watched']),
            ('The cat ___ on the sofa.', 'sleeps', ['sleep', 'sleeps', 'sleeping', 'slept']),
            ('I ___ my teeth twice a day.', 'brush', ['brush', 'brushes', 'brushing', 'brushed']),
            ('You ___ very kind.', 'are', ['is', 'are', 'am', 'be']),
            ('It ___ cold in winter.', 'is', ['is', 'are', 'be', 'being']),
        ],
        # Quiz 1 — Articles (A1)
        [
            ('I saw ___ elephant at the zoo.', 'an', ['a', 'an', 'the', 'no article']),
            ('She is ___ honest person.', 'an', ['a', 'an', 'the', 'no article']),
            ('He bought ___ umbrella.', 'an', ['a', 'an', 'the', 'no article']),
            ('There is ___ cat on the roof.', 'a', ['a', 'an', 'the', 'no article']),
            ('___ sun is shining today.', 'The', ['A', 'An', 'The', 'no article']),
            ('I need ___ hour to finish.', 'an', ['a', 'an', 'the', 'no article']),
            ('She plays ___ guitar well.', 'the', ['a', 'an', 'the', 'no article']),
        ],
        # Quiz 2 — Past Tense (B1)
        [
            ('Yesterday I ___ to the cinema.', 'went', ['go', 'went', 'gone', 'going']),
            ('She ___ her homework before dinner.', 'had finished', ['finished', 'has finished', 'had finished', 'finishes']),
            ('They ___ in Paris for five years.', 'lived', ['live', 'lived', 'have lived', 'living']),
            ('When I arrived, the meeting ___ already started.', 'had', ['has', 'had', 'was', 'did']),
            ('We ___ a great time at the party.', 'had', ['have', 'had', 'has', 'having']),
            ('He ___ his keys yesterday.', 'lost', ['loses', 'lost', 'losing', 'loss']),
            ('The movie ___ at 8 PM last night.', 'started', ['starts', 'started', 'starting', 'start']),
        ],
        # Quiz 3 — Travel Vocabulary (B1)
        [
            ('A person who travels by plane is a ___.', 'passenger', ['passenger', 'pilot', 'driver', 'tourist']),
            ('The place where planes land is called ___.', 'airport', ['station', 'airport', 'port', 'terminal']),
            ('To reserve a hotel room is to ___ a room.', 'book', ['book', 'buy', 'rent', 'order']),
            ('A short trip for pleasure is called a ___.', 'getaway', ['getaway', 'commute', 'journey', 'errand']),
            ('Your ___ is the bag you carry when traveling.', 'luggage', ['luggage', 'groceries', 'backpack', 'purse']),
            ('A ___ is a place to stay while traveling.', 'hotel', ['hotel', 'office', 'school', 'hospital']),
            ('To ___ means to arrive and register at a hotel.', 'check in', ['check in', 'check out', 'check up', 'check off']),
        ],
        # Quiz 4 — Conditionals (C1)
        [
            ('If I ___ rich, I would travel the world.', 'were', ['was', 'were', 'am', 'will be']),
            ('If she had studied, she ___ the exam.', 'would have passed', ['passes', 'would pass', 'would have passed', 'passed']),
            ('Unless you hurry, you ___ the train.', 'will miss', ['miss', 'will miss', 'would miss', 'missed']),
            ('If I had known, I ___ to the party.', 'would have gone', ['go', 'will go', 'would have gone', 'went']),
            ('Were I you, I ___ accept the offer.', 'would', ['will', 'would', 'shall', 'should']),
            ('Had he asked, I ___ him.', 'would have helped', ['help', 'will help', 'would have helped', 'helped']),
        ],
        # Quiz 5 — Irregular Verbs (C1)
        [
            ('The past participle of "go" is ___.', 'gone', ['went', 'gone', 'going', 'goed']),
            ('The past participle of "see" is ___.', 'seen', ['saw', 'seen', 'seeing', 'sawed']),
            ('The past participle of "write" is ___.', 'written', ['wrote', 'written', 'writing', 'writed']),
            ('The past participle of "take" is ___.', 'taken', ['took', 'taken', 'taking', 'taked']),
            ('The past participle of "drive" is ___.', 'driven', ['drove', 'driven', 'driving', 'drived']),
            ('The past participle of "speak" is ___.', 'spoken', ['spoke', 'spoken', 'speaking', 'speaked']),
            ('The past participle of "break" is ___.', 'broken', ['broke', 'broken', 'breaking', 'breaked']),
        ],
    ]

    # Error categories to assign to wrong answers
    error_categories = ['Grammar', 'Vocabulary', 'Conjugation', 'Spelling']

    quizzes_created = 0
    submissions_created = 0
    reports_created = 0

    for qi, (title, topic, level, qtype, cls_idx) in enumerate(quiz_data):
        cls, cls_level = classes[cls_idx]
        cls_students = distribution[cls_idx][1]
        questions_data = question_banks[qi]

        quiz, created = Quiz.objects.get_or_create(
            title=title,
            enrolled_class=cls,
            defaults={
                'topic': topic,
                'level': level,
                'question_type': qtype,
                'published_at': timezone.now(),
                'created_by': teacher,
            },
        )
        if created:
            quizzes_created += 1
            print(f'  Quiz créé : {quiz.title} ({cls.name})')

            # Create questions
            for qdata in questions_data:
                prompt, correct, options = qdata
                Question.objects.create(
                    quiz=quiz,
                    prompt=prompt,
                    correct_answer=correct,
                    options=options,
                    question_type=qtype,
                )
        else:
            print(f'  Quiz existant : {quiz.title}')

        # Create submissions for each student in this class
        existing_subs = set(
            Submission.objects
            .filter(quiz=quiz)
            .values_list('student_id', flat=True)
        )

        for student in cls_students:
            if student.id in existing_subs:
                continue

            questions = list(quiz.questions.all())
            if not questions:
                continue

            # Simulate: each student gets some wrong answers (randomly)
            num_wrong = random.randint(1, min(4, len(questions)))
            wrong_indices = set(random.sample(range(len(questions)), num_wrong))

            correct_count = len(questions) - num_wrong
            score = round(correct_count / len(questions) * 100, 2)

            submission = Submission.objects.create(
                quiz=quiz,
                student=student,
                score=score,
            )
            submissions_created += 1

            # Create submission answers
            for qi2, question in enumerate(questions):
                is_correct = qi2 not in wrong_indices
                if is_correct:
                    student_answer = question.correct_answer
                else:
                    # Pick a wrong option
                    wrong_options = [o for o in (question.options or []) if o != question.correct_answer]
                    student_answer = random.choice(wrong_options) if wrong_options else 'wrong'

                answer = SubmissionAnswer.objects.create(
                    submission=submission,
                    question=question,
                    student_answer=student_answer,
                    is_correct=is_correct,
                    error_category=(random.choice(error_categories) if not is_correct else None),
                )

            # Create ErrorReport directly (without calling AI)
            wrong_answers = SubmissionAnswer.objects.filter(
                submission=submission, is_correct=False
            )
            counts = {'Grammar': 0, 'Vocabulary': 0, 'Conjugation': 0, 'Spelling': 0}
            for wa in wrong_answers:
                if wa.error_category in counts:
                    counts[wa.error_category] += 1
            total_errors = sum(counts.values())

            ErrorReport.objects.update_or_create(
                submission=submission,
                defaults={
                    'student': student,
                    'grammar_count': counts['Grammar'],
                    'vocabulary_count': counts['Vocabulary'],
                    'conjugation_count': counts['Conjugation'],
                    'spelling_count': counts['Spelling'],
                    'total_errors': total_errors,
                    'analysis_status': ErrorReport.AnalysisStatus.COMPLETE,
                },
            )
            reports_created += 1

            # Create notification for exercises ready
            Notification.objects.get_or_create(
                user=student,
                notification_type=Notification.NotificationType.EXERCISES_READY,
                message=f'Your personalized exercises are ready based on "{quiz.title}".',
                defaults={'is_read': random.choice([True, False])},
            )

    # Create some quiz-available notifications
    for (cls, _), cls_students in distribution:
        for quiz in cls.quizzes.filter(published_at__isnull=False):
            for student in cls_students:
                Notification.objects.get_or_create(
                    user=student,
                    notification_type=Notification.NotificationType.NEW_QUIZ,
                    message=f'New quiz "{quiz.title}" is available in {cls.name}.',
                    defaults={'is_read': random.choice([True, False])},
                )

    print('\n=== Résumé ===')
    print(f'Teachers : {User.objects.filter(role="Teacher").count()}')
    print(f'Students : {User.objects.filter(role="Student").count()}')
    print(f'Classes : {Class.objects.count()}')
    print(f'Enrollments : {Enrollment.objects.count()}')
    print(f'Quizzes : {Quiz.objects.count()}')
    print(f'Questions : {Question.objects.count()}')
    print(f'Submissions : {Submission.objects.count()}')
    print(f'Error Reports : {ErrorReport.objects.count()}')
    print(f'Notifications : {Notification.objects.count()}')
    print('\nMots de passe : Test1234! pour tous les comptes')
    print(f'\nTeacher login : {teacher_email} / Test1234!')


if __name__ == '__main__':
    print('=== Peuplement de la base de données ===\n')
    run()
