"""
Synchronized WebSocket consumer for real-time classroom challenges (Kahoot-style).

Flow:
  1. Lobby (`pending`)        -> Teacher & students see joined players in real time.
  2. Teacher sends start_game -> Server broadcasts Question 0 to BOTH teacher & students.
  3. Students answer          -> Server records answer & broadcasts `answer_progress` (X/Y answered).
  4. All answered OR timeout  -> Server broadcasts `question_reveal` (solution + updated leaderboard).
  5. Teacher sends next_question -> Broadcasts next question, or `game_over` after last question.
"""
import asyncio
import json
import time
from channels.generic.websocket import AsyncWebsocketConsumer
from channels.db import database_sync_to_async
from django.utils import timezone

DEFAULT_QUESTION_TIMEOUT = 20

# In-memory room state per challenge_id (single-process InMemoryChannelLayer)
_ROOMS: dict[str, dict] = {}


def _get_room(challenge_id: str) -> dict:
    if challenge_id not in _ROOMS:
        _ROOMS[challenge_id] = {
            'phase': 'lobby',  # lobby | question | reveal | finished
            'current_index': -1,
            'answered_users': set(),
            'connected_channels': {},  # channel_name -> user_id
            'question_started_at': 0.0,
            'question_results': {},  # student_id -> {is_correct, points_earned, student_answer}
            'timer_task': None,
        }
    return _ROOMS[challenge_id]


def _option_counts(room: dict) -> dict[str, int]:
    counts: dict[str, int] = {}
    for res in room['question_results'].values():
        ans = (res.get('student_answer') or '').strip().lower()
        if ans:
            counts[ans] = counts.get(ans, 0) + 1
    return counts


def _connected_student_ids(room: dict) -> set[str]:
    return set(room['connected_channels'].values())


class ChallengeConsumer(AsyncWebsocketConsumer):

    # ── connection lifecycle ──────────────────────────────────────────────────

    async def connect(self):
        self.joined_group = False
        self.is_monitor = False
        self.challenge_id = self.scope['url_route']['kwargs']['challenge_id']
        self.room_group = f'challenge_{self.challenge_id}'
        self.user = self.scope.get('user')

        if not self.user or not self.user.is_authenticated:
            await self.close(code=4001)
            return

        self.challenge = await self.get_challenge()
        if self.challenge is None:
            await self.close(code=4004)
            return

        if self.challenge.status == 'cancelled':
            await self.close(code=4002)
            return

        if self.user.role == 'Teacher':
            if str(self.challenge.teacher_id) != str(self.user.id):
                await self.close(code=4003)
                return
            self.is_monitor = True
        elif self.user.role == 'Student':
            if self.challenge.status == 'finished':
                enrolled = await self.is_student_enrolled()
                if not enrolled:
                    await self.close(code=4003)
                    return
            else:
                participant = await self.get_or_create_participant()
                if participant is None:
                    await self.close(code=4003)
                    return
                self.participant_id = str(participant.id)
        else:
            await self.close(code=4003)
            return

        await self.channel_layer.group_add(self.room_group, self.channel_name)
        self.joined_group = True
        await self.accept()

        room = _get_room(self.challenge_id)
        if not self.is_monitor and self.challenge.status != 'finished':
            room['connected_channels'][self.channel_name] = str(self.user.id)

        standings = await self.get_standings()
        questions = await self.get_questions()

        await self.send(text_data=json.dumps({
            'type':             'challenge_state',
            'status':           self.challenge.status,
            'quiz_id':          str(self.challenge.quiz_id),
            'quiz_title':       self.challenge.quiz.title,
            'class_name':       self.challenge.target_class.name,
            'question_count':   len(questions),
            'duration_minutes': self.challenge.duration_minutes,
            'participants':     standings,
        }))

        if self.challenge.status == 'finished':
            room['phase'] = 'finished'
            await self.send(text_data=json.dumps({
                'type':         'game_over',
                'participants': standings,
            }))
            return

        if not self.is_monitor:
            await self.channel_layer.group_send(
                self.room_group,
                {'type': 'score_update_event', 'participants': standings},
            )

        # Sync late-joining / reconnecting client with current room phase
        if self.challenge.status == 'active' and questions:
            idx = room['current_index']
            timeout = await self.get_quiz_timeout()
            if idx < 0:
                idx = 0
                room['current_index'] = 0
                room['phase'] = 'question'
                room['question_started_at'] = time.monotonic()
                if room['timer_task'] is None:
                    room['timer_task'] = asyncio.create_task(
                        self._auto_reveal_after(0, timeout + 1)
                    )

            if idx < len(questions):
                q = questions[idx]
                if room['phase'] == 'reveal':
                    await self.send(text_data=json.dumps({
                        'type':           'question_reveal',
                        'index':          idx,
                        'total':          len(questions),
                        'question_id':    str(q.id),
                        'prompt':         q.prompt,
                        'options':        q.options,
                        'question_type':  q.question_type,
                        'correct_answer': q.correct_answer,
                        'participants':   standings,
                        'results':        room['question_results'],
                    }))
                else:
                    elapsed = int(time.monotonic() - room['question_started_at'])
                    remaining = max(1, timeout - elapsed) if room['question_started_at'] > 0 else timeout
                    await self._send_question_to_self(q, idx, len(questions), remaining)
                    if not self.is_monitor and str(self.user.id) in room['answered_users']:
                        await self.send(text_data=json.dumps({
                            'type':           'answer_received',
                            'question_id':    str(q.id),
                            'answered_count': len(room['answered_users']),
                            'total_players':  len(_connected_student_ids(room)) or len(standings),
                        }))
                    elif self.is_monitor:
                        await self.send(text_data=json.dumps({
                            'type':           'answer_progress',
                            'answered_count': len(room['answered_users']),
                            'total_players':  len(_connected_student_ids(room)) or len(standings),
                            'answered_ids':   list(room['answered_users']),
                            'option_counts':  _option_counts(room),
                        }))

    async def disconnect(self, close_code):
        if getattr(self, 'joined_group', False):
            try:
                await self.channel_layer.group_discard(self.room_group, self.channel_name)
            except Exception:
                pass

        if not getattr(self, 'is_monitor', True) and hasattr(self, 'challenge_id'):
            room = _get_room(self.challenge_id)
            room['connected_channels'].pop(self.channel_name, None)
            connected_ids = _connected_student_ids(room)
            # If all remaining connected students have answered, reveal immediately
            if (
                room['phase'] == 'question'
                and connected_ids
                and connected_ids.issubset(room['answered_users'])
            ):
                await self._reveal_current_question()

    # ── receive from client ───────────────────────────────────────────────────

    async def receive(self, text_data):
        try:
            data = json.loads(text_data)
        except json.JSONDecodeError:
            return

        msg_type = data.get('type')
        if getattr(self, 'is_monitor', False):
            if msg_type == 'start_game':
                await self.handle_start_game()
            elif msg_type == 'next_question':
                await self.handle_next_question()
            elif msg_type == 'reveal_now':
                await self._reveal_current_question()
            elif msg_type == 'end_game':
                await self._finish_game()
            return

        if msg_type == 'answer':
            await self.handle_answer(data)

    # ── teacher controls ──────────────────────────────────────────────────────

    async def handle_start_game(self):
        if not self.is_monitor:
            return
        questions = await self.get_questions()
        if not questions:
            await self.send(text_data=json.dumps({
                'type':    'error',
                'message': 'This quiz has no questions.',
            }))
            return

        await self.activate_challenge()
        await self._broadcast_question(0, questions)

    async def handle_next_question(self):
        if not self.is_monitor:
            return
        room = _get_room(self.challenge_id)
        questions = await self.get_questions()
        next_idx = room['current_index'] + 1
        if next_idx >= len(questions):
            await self._finish_game()
        else:
            await self._broadcast_question(next_idx, questions)

    async def _broadcast_question(self, index: int, questions: list):
        room = _get_room(self.challenge_id)
        if room['timer_task'] is not None:
            room['timer_task'].cancel()
            room['timer_task'] = None

        timeout = await self.get_quiz_timeout()
        q = questions[index]

        room['phase'] = 'question'
        room['current_index'] = index
        room['answered_users'] = set()
        room['question_results'] = {}
        room['question_started_at'] = time.monotonic()

        await self.channel_layer.group_send(
            self.room_group,
            {
                'type':          'question_event',
                'index':         index,
                'total':         len(questions),
                'question_id':   str(q.id),
                'prompt':        q.prompt,
                'options':       q.options,
                'question_type': q.question_type,
                'timeout':       timeout,
            },
        )

        # Schedule auto-reveal when timer expires (+1s grace for client latency)
        room['timer_task'] = asyncio.create_task(
            self._auto_reveal_after(index, timeout + 1)
        )

    async def _auto_reveal_after(self, expected_index: int, delay: int):
        try:
            await asyncio.sleep(delay)
            room = _get_room(self.challenge_id)
            if room['phase'] == 'question' and room['current_index'] == expected_index:
                await self._reveal_current_question()
        except asyncio.CancelledError:
            pass

    # ── answer handling ───────────────────────────────────────────────────────

    async def handle_answer(self, data):
        question_id = data.get('question_id')
        student_answer = (data.get('answer') or '').strip()

        if not question_id:
            return

        room = _get_room(self.challenge_id)
        if room['phase'] != 'question':
            return

        questions = await self.get_questions()
        if not questions or room['current_index'] >= len(questions):
            return
        current_q = questions[room['current_index']]
        if str(current_q.id) != str(question_id):
            return

        user_id = str(self.user.id)
        if user_id in room['answered_users']:
            return

        timeout = await self.get_quiz_timeout()
        elapsed = int(round(time.monotonic() - room['question_started_at']))
        elapsed = max(0, min(timeout, elapsed))

        is_correct = (
            student_answer.lower() == current_q.correct_answer.strip().lower()
        )
        points_earned = 0
        if is_correct:
            speed_bonus = round(50 * (timeout - elapsed) / max(1, timeout))
            points_earned = 100 + speed_bonus

        already_answered = await self.has_answered(question_id)
        if not already_answered:
            await self.record_answer_and_score(
                current_q, student_answer, is_correct, elapsed, points_earned, room['current_index']
            )
        else:
            points_earned = 0

        room['answered_users'].add(user_id)
        room['question_results'][user_id] = {
            'is_correct':     is_correct,
            'points_earned':  points_earned,
            'student_answer': student_answer,
        }

        standings = await self.get_standings()
        connected_ids = _connected_student_ids(room)
        total_players = len(connected_ids) if connected_ids else len(standings)
        answered_count = len(room['answered_users'])

        # Acknowledge receipt to this student (without revealing solution yet)
        await self.send(text_data=json.dumps({
            'type':           'answer_received',
            'question_id':    question_id,
            'answered_count': answered_count,
            'total_players':  total_players,
        }))

        # Broadcast progress to room (teacher sees live "3 / 5 answered" + option bars)
        await self.channel_layer.group_send(
            self.room_group,
            {
                'type':           'answer_progress_event',
                'answered_count': answered_count,
                'total_players':  total_players,
                'answered_ids':   list(room['answered_users']),
                'option_counts':  _option_counts(room),
            },
        )

        # If all connected students have answered, reveal solution + leaderboard immediately!
        if connected_ids and connected_ids.issubset(room['answered_users']):
            await self._reveal_current_question()

    async def _reveal_current_question(self):
        room = _get_room(self.challenge_id)
        if room['phase'] != 'question':
            return
        room['phase'] = 'reveal'

        if room['timer_task'] is not None:
            room['timer_task'].cancel()
            room['timer_task'] = None

        questions = await self.get_questions()
        idx = room['current_index']
        if idx < 0 or idx >= len(questions):
            return

        q = questions[idx]
        standings = await self.get_standings()

        await self.channel_layer.group_send(
            self.room_group,
            {
                'type':           'question_reveal_event',
                'index':          idx,
                'total':          len(questions),
                'question_id':    str(q.id),
                'prompt':         q.prompt,
                'options':        q.options,
                'question_type':  q.question_type,
                'correct_answer': q.correct_answer,
                'participants':   standings,
                'results':        room['question_results'],
            },
        )

    # ── game helpers ──────────────────────────────────────────────────────────

    async def _send_question_to_self(self, question, index, total, timeout):
        await self.send(text_data=json.dumps({
            'type':          'question',
            'index':         index,
            'total':         total,
            'question_id':   str(question.id),
            'prompt':        question.prompt,
            'options':       question.options,
            'question_type': question.question_type,
            'timeout':       timeout,
        }))

    async def _finish_game(self):
        room = _get_room(self.challenge_id)
        room['phase'] = 'finished'
        if room['timer_task'] is not None:
            room['timer_task'].cancel()
            room['timer_task'] = None

        await self.mark_all_participants_finished()
        await self.mark_challenge_finished()
        standings = await self.get_standings()
        await self.channel_layer.group_send(
            self.room_group,
            {'type': 'game_over_event', 'participants': standings},
        )

    # ── channel layer event handlers ──────────────────────────────────────────

    async def score_update_event(self, event):
        await self.send(text_data=json.dumps({
            'type':         'score_update',
            'participants': event['participants'],
        }))

    async def answer_progress_event(self, event):
        await self.send(text_data=json.dumps({
            'type':           'answer_progress',
            'answered_count': event['answered_count'],
            'total_players':  event['total_players'],
            'answered_ids':   event.get('answered_ids', []),
            'option_counts':  event.get('option_counts', {}),
        }))

    async def question_event(self, event):
        # Sent to BOTH teacher monitor AND all students!
        await self.send(text_data=json.dumps({
            'type':          'question',
            'index':         event['index'],
            'total':         event['total'],
            'question_id':   event['question_id'],
            'prompt':        event['prompt'],
            'options':       event['options'],
            'question_type': event['question_type'],
            'timeout':       event['timeout'],
        }))

    async def question_reveal_event(self, event):
        await self.send(text_data=json.dumps({
            'type':           'question_reveal',
            'index':          event['index'],
            'total':          event['total'],
            'question_id':    event['question_id'],
            'prompt':         event['prompt'],
            'options':        event['options'],
            'question_type':  event['question_type'],
            'correct_answer': event['correct_answer'],
            'participants':   event['participants'],
            'results':        event['results'],
        }))

    async def game_over_event(self, event):
        await self.send(text_data=json.dumps({
            'type':         'game_over',
            'participants': event['participants'],
        }))

    async def challenge_cancelled_event(self, event):
        await self.send(text_data=json.dumps({'type': 'challenge_cancelled'}))

    # ── DB helpers ────────────────────────────────────────────────────────────

    @database_sync_to_async
    def activate_challenge(self):
        from .models import Challenge
        Challenge.objects.filter(
            pk=self.challenge_id,
            status__in=[Challenge.Status.PENDING, Challenge.Status.ACTIVE],
        ).update(status=Challenge.Status.ACTIVE, started_at=timezone.now())

    @database_sync_to_async
    def get_challenge(self):
        from .models import Challenge
        try:
            return Challenge.objects.select_related('teacher', 'quiz', 'target_class').get(
                pk=self.challenge_id
            )
        except Challenge.DoesNotExist:
            return None

    @database_sync_to_async
    def is_student_enrolled(self):
        from classes.models import Enrollment
        return Enrollment.objects.filter(
            student=self.user, enrolled_class=self.challenge.target_class
        ).exists()

    @database_sync_to_async
    def get_or_create_participant(self):
        from .models import ChallengeParticipant
        from classes.models import Enrollment
        if not Enrollment.objects.filter(
            student=self.user, enrolled_class=self.challenge.target_class
        ).exists():
            return None
        participant, _ = ChallengeParticipant.objects.get_or_create(
            challenge_id=self.challenge_id,
            student=self.user,
        )
        return participant

    @database_sync_to_async
    def get_questions(self):
        from quizzes.models import Question
        return list(Question.objects.filter(quiz=self.challenge.quiz).order_by('id'))

    @database_sync_to_async
    def get_quiz_timeout(self):
        from quizzes.models import Quiz
        quiz = Quiz.objects.get(pk=self.challenge.quiz_id)
        return quiz.time_limit_seconds or DEFAULT_QUESTION_TIMEOUT

    @database_sync_to_async
    def has_answered(self, question_id):
        from .models import ChallengeAnswer
        return ChallengeAnswer.objects.filter(
            challenge_id=self.challenge_id,
            question_id=question_id,
            player=self.user,
        ).exists()

    @database_sync_to_async
    def record_answer_and_score(
        self, question, student_answer, is_correct, time_spent, points_earned, q_index
    ):
        from django.db import transaction
        from django.db.models import F
        from .models import ChallengeAnswer, ChallengeParticipant

        with transaction.atomic():
            ChallengeAnswer.objects.create(
                challenge_id=self.challenge_id,
                question=question,
                player=self.user,
                student_answer=student_answer,
                is_correct=is_correct,
                time_spent_seconds=time_spent,
            )
            participant = ChallengeParticipant.objects.select_for_update().get(
                challenge_id=self.challenge_id,
                student=self.user,
            )
            if points_earned > 0:
                participant.score = F('score') + points_earned
            participant.current_question_index = q_index
            participant.save(update_fields=['score', 'current_question_index'])

    @database_sync_to_async
    def mark_all_participants_finished(self):
        from .models import ChallengeParticipant
        ChallengeParticipant.objects.filter(
            challenge_id=self.challenge_id,
            finished_at__isnull=True,
        ).update(finished_at=timezone.now())

    @database_sync_to_async
    def mark_challenge_finished(self):
        from .models import Challenge
        Challenge.objects.filter(pk=self.challenge_id).update(
            status=Challenge.Status.FINISHED,
            finished_at=timezone.now(),
        )

    @database_sync_to_async
    def get_standings(self):
        from .models import ChallengeParticipant, ChallengeAnswer
        participants = (
            ChallengeParticipant.objects.filter(challenge_id=self.challenge_id)
            .select_related('student')
            .order_by('-score', 'joined_at')
        )
        correct_by_user = {}
        for ans in ChallengeAnswer.objects.filter(
            challenge_id=self.challenge_id, is_correct=True
        ).values_list('player_id', flat=True):
            uid = str(ans)
            correct_by_user[uid] = correct_by_user.get(uid, 0) + 1
        return [
            {
                'student_id':     str(p.student_id),
                'display_name':   p.student.display_name,
                'score':          p.score,
                'correct_count':  correct_by_user.get(str(p.student_id), 0),
                'finished':       p.finished_at is not None,
                'question_index': p.current_question_index,
            }
            for p in participants
        ]
