"""Seed sample content — lessons, quizzes, and announcements."""
import os
import django
from datetime import timedelta
from django.utils import timezone

os.environ.setdefault('DJANGO_SETTINGS_MODULE', 'teachenglish.settings')
django.setup()

from accounts.models import User
from classes.models import Class
from content.models import Lesson, Announcement
from quizzes.models import Quiz, Question

teacher = User.objects.get(email='teacher@test.com')
classes = Class.objects.filter(teacher=teacher)
if not classes:
    print('No classes found for teacher@test.com')
    exit()

now = timezone.now()

# ── Sample lessons per class ─────────────────────────────────────────────────

lesson_templates = {
    'A1': [
        ('Greetings & Introductions',
         'Learn how to introduce yourself and greet people in everyday situations.',
         [
             {'type': 'text', 'content': 'In English, there are many ways to say hello. The most common greeting is "Hello" or "Hi".'},
             {'type': 'text', 'content': 'To introduce yourself, you can say: "My name is..." or "I am..." followed by your name.'},
             {'type': 'tip', 'content': 'Remember: in informal situations, "Hi" is more common than "Hello".'},
         ]),
        ('Numbers 1-20',
         'Master counting from one to twenty in English.',
         [
             {'type': 'text', 'content': 'The numbers 1-10 are: one, two, three, four, five, six, seven, eight, nine, ten.'},
             {'type': 'text', 'content': 'From 11-20: eleven, twelve, thirteen, fourteen, fifteen, sixteen, seventeen, eighteen, nineteen, twenty.'},
         ]),
        ('The verb "to be"',
         'Learn the present tense of the verb "to be" — am, is, are.',
         [
             {'type': 'text', 'content': 'I am, You are, He/She/It is, We are, They are.'},
             {'type': 'tip', 'content': 'Contractions: I\'m, You\'re, He\'s, She\'s, It\'s, We\'re, They\'re.'},
             {'type': 'text', 'content': 'Example: "I am a student. She is my teacher. We are in class."'},
         ]),
    ],
    'B1': [
        ('Present Perfect vs Past Simple',
         'Understand when to use the present perfect and when to use the past simple.',
         [
             {'type': 'text', 'content': 'The present perfect connects the past to the present: "I have lived here for 5 years."'},
             {'type': 'text', 'content': 'The past simple is used for completed actions in the past: "I lived in Paris in 2019."'},
             {'type': 'tip', 'content': 'Key words for present perfect: just, already, yet, ever, never, for, since.'},
             {'type': 'text', 'content': 'Example: "I have already eaten" (present perfect) vs "I ate at 8pm" (past simple).'},
         ]),
        ('Conditionals: Zero, First & Second',
         'Learn the three main types of conditional sentences in English.',
         [
             {'type': 'text', 'content': 'Zero conditional (facts): If + present, present. "If you heat ice, it melts."'},
             {'type': 'text', 'content': 'First conditional (real future): If + present, will + verb. "If it rains, I will stay home."'},
             {'type': 'text', 'content': 'Second conditional (hypothetical): If + past, would + verb. "If I were rich, I would travel."'},
             {'type': 'tip', 'content': 'In the second conditional, use "were" for all subjects: "If I were you..."'},
         ]),
        ('Phrasal Verbs for Daily Life',
         'Common phrasal verbs you need for everyday communication.',
         [
             {'type': 'text', 'content': 'Wake up = to stop sleeping. "I wake up at 7am every day."'},
             {'type': 'text', 'content': 'Look after = to take care of. "She looks after her little brother."'},
             {'type': 'text', 'content': 'Give up = to stop trying. "Don\'t give up on your dreams!"'},
             {'type': 'text', 'content': 'Turn out = to result. "It turned out to be a great day."'},
         ]),
    ],
    'C1': [
        ('Advanced Linking & Connected Speech',
         'Master the sound linking techniques that native speakers use naturally.',
         [
             {'type': 'text', 'content': 'Consonant-to-vowel linking: "an apple" sounds like "a-napple."'},
             {'type': 'text', 'content': 'Elision: dropping sounds in fast speech. "Next door" often sounds like "neck store."'},
             {'type': 'tip', 'content': 'Practice with shadowing: repeat after a native speaker recording, matching their rhythm exactly.'},
             {'type': 'text', 'content': 'Weak forms: "can" becomes /kən/, "to" becomes /tə/ in unstressed positions.'},
         ]),
        ('Nuanced Modal Verbs',
         'Expressing probability, obligation, and deduction with advanced modals.',
         [
             {'type': 'text', 'content': '"Must have + past participle" = strong deduction about the past. "She must have forgotten."'},
             {'type': 'text', 'content': '"Could have" = past possibility. "He could have taken the train."'},
             {'type': 'text', 'content': '"Should have" = past regret or criticism. "You should have told me."'},
             {'type': 'tip', 'content': '"Ought to have" is a more formal alternative to "should have."'},
         ]),
    ],
}

# ── Sample announcements per class ────────────────────────────────────────────

announcement_templates = [
    ('Reminder: Quiz on Friday! Don\'t forget to review the last lesson before the quiz. Good luck! 📚', -2),
    ('Welcome to our new class! Feel free to ask questions anytime. Let\'s have a great semester together. 🎉', -10),
    ('Class cancelled tomorrow due to a scheduling conflict. We will resume on Thursday.', -1),
    ('New study materials have been uploaded. Check the materials tab for extra practice worksheets.', -5),
]

# ── Sample quizzes per class ──────────────────────────────────────────────────

quiz_templates = {
    'A1': [
        ('Quiz: Greetings', 'Greetings and Introductions', 'multiple_choice', 7, [
            ('How do you formally greet someone in the morning?', 'Good morning', ['Good night', 'Good morning', 'Goodbye', 'Hello night']),
            ('What do you say when you leave?', 'Goodbye', ['Hello', 'Goodbye', 'Thank you', 'Please']),
            ('"My name ___ John." Fill the blank.', 'is', ['am', 'is', 'are', 'be']),
        ]),
    ],
    'B1': [
        ('Quiz: Present Perfect', 'Present Perfect vs Past Simple', 'fill_in_the_blank', 5, [
            ('I ___ (live) here for 5 years.', 'have lived', None),
            ('She ___ (go) to Paris last summer.', 'went', None),
            ('They ___ already ___ (finish) their homework.', 'have finished', None),
        ]),
    ],
    'C1': [
        ('Quiz: Connected Speech', 'Advanced Linking & Connected Speech', 'multiple_choice', 10, [
            ('In "an apple," what happens in natural speech?', 'The consonant links to the vowel', ['Nothing happens', 'The consonant links to the vowel', 'The vowel is dropped', 'Both words merge into one']),
            ('What is elision?', 'Dropping sounds in fast speech', ['Adding sounds', 'Dropping sounds in fast speech', 'Changing word order', 'Speaking louder']),
        ]),
    ],
}

# ── Seed ──────────────────────────────────────────────────────────────────────

created_lessons = 0
created_quizzes = 0
created_announcements = 0

for cls in classes:
    # Detect level from class name
    level = None
    for lv in ['A1', 'A2', 'B1', 'B2', 'C1', 'C2']:
        if lv in cls.name:
            level = lv
            break

    # ── Lessons ──
    if level and level in lesson_templates:
        for i, (title, desc, blocks) in enumerate(lesson_templates[level]):
            # Skip if already exists
            if Lesson.objects.filter(enrolled_class=cls, title=title).exists():
                continue
            days_ago = i * 3 + 1
            Lesson.objects.create(
                enrolled_class=cls,
                teacher=teacher,
                title=title,
                description=desc,
                blocks=blocks,
                published=True,
                published_at=now - timedelta(days=days_ago),
            )
            created_lessons += 1

    # ── Announcements ──
    for body, days_ago in announcement_templates:
        if Announcement.objects.filter(enrolled_class=cls, body=body).exists():
            continue
        Announcement.objects.create(
            enrolled_class=cls,
            teacher=teacher,
            body=body,
            published=True,
            published_at=now - timedelta(days=abs(days_ago)),
        )
        created_announcements += 1

    # ── Quizzes ──
    if level and level in quiz_templates:
        for title, topic, qtype, deadline_days, questions_data in quiz_templates[level]:
            if Quiz.objects.filter(enrolled_class=cls, title=title).exists():
                continue
            quiz = Quiz.objects.create(
                enrolled_class=cls,
                title=title,
                topic=topic,
                level=level,
                question_type=qtype,
                deadline=now + timedelta(days=deadline_days),
                published_at=now - timedelta(days=1),
                created_by=teacher,
            )
            for prompt, correct, options in questions_data:
                Question.objects.create(
                    quiz=quiz,
                    prompt=prompt,
                    correct_answer=correct,
                    options=options,
                    question_type=qtype,
                )
            created_quizzes += 1

print(f'✅ Created: {created_lessons} lessons, {created_quizzes} quizzes, {created_announcements} announcements')
print(f'Total now: {Lesson.objects.count()} lessons, {Quiz.objects.count()} quizzes, {Announcement.objects.count()} announcements')
