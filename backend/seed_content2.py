"""Seed content for the 'iii' class by Conan."""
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

teacher = User.objects.get(email='conan@gmail.com')
cls = Class.objects.get(name='iii', teacher=teacher)
now = timezone.now()

lessons = [
    ('Basic English Conversation', 'Everyday phrases for simple conversations.', [
        {'type': 'text', 'content': 'Starting a conversation: Hi, how are you? What do you do?'},
        {'type': 'text', 'content': 'Common responses: I am fine, thank you. I work as a teacher.'},
        {'type': 'tip', 'content': 'Always smile and maintain eye contact when greeting someone!'},
    ]),
    ('Food and Drink Vocabulary', 'Learn words for common foods and beverages.', [
        {'type': 'text', 'content': 'Fruits: apple, banana, orange, grapes, strawberry.'},
        {'type': 'text', 'content': 'Meals: breakfast, lunch, dinner. Drinks: water, coffee, tea, juice.'},
    ]),
]

for i, (title, desc, blocks) in enumerate(lessons):
    if Lesson.objects.filter(enrolled_class=cls, title=title).exists():
        print(f'  ~ Lesson exists: {title}')
        continue
    Lesson.objects.create(
        enrolled_class=cls, teacher=teacher, title=title,
        description=desc, blocks=blocks, published=True,
        published_at=now - timedelta(days=i * 2 + 3),
    )
    print(f'  + Lesson: {title}')

anns = [
    'Homework due next Monday - complete exercises 1-5 on page 42.',
    'Great job everyone on the last quiz! Keep up the good work!',
]
for j, body in enumerate(anns):
    if Announcement.objects.filter(enrolled_class=cls, body=body).exists():
        continue
    Announcement.objects.create(
        enrolled_class=cls, teacher=teacher, body=body,
        published=True, published_at=now - timedelta(days=j * 4 + 1),
    )
    print(f'  + Announcement: {body[:40]}...')

if not Quiz.objects.filter(enrolled_class=cls, title='Quiz: Conversation Basics').exists():
    quiz = Quiz.objects.create(
        enrolled_class=cls, title='Quiz: Conversation Basics',
        topic='Everyday Conversation', level='A2',
        question_type='multiple_choice',
        deadline=now + timedelta(days=6),
        published_at=now - timedelta(days=1),
        created_by=teacher,
    )
    Question.objects.create(
        quiz=quiz,
        prompt='What do you say when you meet someone for the first time?',
        correct_answer='Nice to meet you',
        options=['Nice to meet you', 'See you later', 'Goodbye', 'Sorry'],
        question_type='multiple_choice',
    )
    Question.objects.create(
        quiz=quiz,
        prompt="How do you ask about someone's job?",
        correct_answer='What do you do?',
        options=['What do you do?', 'Where are you?', 'How is your job?', 'Why your job?'],
        question_type='multiple_choice',
    )
    print('  + Quiz: Quiz: Conversation Basics')

print(f'\nDone! Totals: {Lesson.objects.count()} lessons, {Quiz.objects.count()} quizzes, {Announcement.objects.count()} announcements')
