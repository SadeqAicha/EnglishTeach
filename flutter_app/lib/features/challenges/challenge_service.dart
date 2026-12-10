import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../../core/api/api_client.dart';

/// Derives the WebSocket base URL from the HTTP base URL.
String get kWsBase {
  final uri = Uri.parse(kBaseUrl);
  final scheme = uri.scheme == 'https' ? 'wss' : 'ws';
  return '$scheme://${uri.authority}';
}

// ── Participant standings ─────────────────────────────────────────────────────

class ParticipantStanding {
  final String studentId;
  final String displayName;
  final int score;
  final int correctCount;
  final bool finished;
  final int questionIndex;

  const ParticipantStanding({
    required this.studentId,
    required this.displayName,
    required this.score,
    this.correctCount = 0,
    required this.finished,
    required this.questionIndex,
  });

  factory ParticipantStanding.fromJson(Map<String, dynamic> j) =>
      ParticipantStanding(
        studentId:     j['student_id']?.toString() ?? '',
        displayName:   (j['display_name'] ?? j['student_name'] ?? 'Student').toString(),
        score:         (j['score'] as num?)?.toInt() ?? 0,
        correctCount:  (j['correct_count'] as num?)?.toInt() ?? 0,
        finished:      j['finished'] as bool? ?? (j['finished_at'] != null),
        questionIndex: (j['question_index'] ?? j['current_question_index'] as num?)?.toInt() ?? -1,
      );

  String get initials {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return '?';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return trimmed[0].toUpperCase();
  }
}

class StudentRevealResult {
  final bool isCorrect;
  final int pointsEarned;
  final String studentAnswer;

  const StudentRevealResult({
    required this.isCorrect,
    required this.pointsEarned,
    required this.studentAnswer,
  });

  factory StudentRevealResult.fromJson(Map<String, dynamic> j) =>
      StudentRevealResult(
        isCorrect:     j['is_correct'] as bool? ?? false,
        pointsEarned:  (j['points_earned'] as num?)?.toInt() ?? 0,
        studentAnswer: j['student_answer'] as String? ?? '',
      );
}

// ── Events received from the server ──────────────────────────────────────────

abstract class ChallengeEvent {}

class ChallengeStateEvent extends ChallengeEvent {
  final String status;
  final String quizId;
  final String quizTitle;
  final String className;
  final int questionCount;
  final int durationMinutes;
  final List<ParticipantStanding> participants;

  ChallengeStateEvent({
    required this.status,
    this.quizId = '',
    required this.quizTitle,
    required this.className,
    required this.questionCount,
    required this.durationMinutes,
    required this.participants,
  });
}

class StandingsEvent extends ChallengeEvent {
  final List<ParticipantStanding> participants;
  StandingsEvent(this.participants);
}

class ChallengeCancelledEvent extends ChallengeEvent {}

class QuestionEvent extends ChallengeEvent {
  final int index;
  final int total;
  final String questionId;
  final String prompt;
  final List<String>? options;
  final String questionType;
  final int timeout;

  QuestionEvent({
    required this.index,
    required this.total,
    required this.questionId,
    required this.prompt,
    this.options,
    required this.questionType,
    required this.timeout,
  });
}

class AnswerReceivedEvent extends ChallengeEvent {
  final String questionId;
  final int answeredCount;
  final int totalPlayers;

  AnswerReceivedEvent({
    required this.questionId,
    required this.answeredCount,
    required this.totalPlayers,
  });
}

class AnswerProgressEvent extends ChallengeEvent {
  final int answeredCount;
  final int totalPlayers;
  final Set<String> answeredIds;
  final Map<String, int> optionCounts;

  AnswerProgressEvent({
    required this.answeredCount,
    required this.totalPlayers,
    this.answeredIds = const {},
    this.optionCounts = const {},
  });
}

class QuestionRevealEvent extends ChallengeEvent {
  final int index;
  final int total;
  final String questionId;
  final String prompt;
  final List<String>? options;
  final String questionType;
  final String correctAnswer;
  final List<ParticipantStanding> participants;
  final Map<String, StudentRevealResult> results;

  QuestionRevealEvent({
    required this.index,
    required this.total,
    required this.questionId,
    required this.prompt,
    this.options,
    required this.questionType,
    required this.correctAnswer,
    required this.participants,
    required this.results,
  });
}

class ScoreUpdateEvent extends ChallengeEvent {
  final List<ParticipantStanding> participants;
  ScoreUpdateEvent(this.participants);
}

class GameOverEvent extends ChallengeEvent {
  final List<ParticipantStanding> participants;
  GameOverEvent(this.participants);
}

class ErrorEvent extends ChallengeEvent {
  final String message;
  ErrorEvent(this.message);
}

class ConnectionClosedEvent extends ChallengeEvent {
  final int? closeCode;
  ConnectionClosedEvent([this.closeCode]);
}

// ── Service ──────────────────────────────────────────────────────────────────

class ChallengeSocketService {
  WebSocketChannel? _channel;
  final _controller = StreamController<ChallengeEvent>.broadcast();

  Stream<ChallengeEvent> get events => _controller.stream;

  void connect(String challengeId, String accessToken) {
    _channel?.sink.close();

    final url = '$kWsBase/ws/challenges/$challengeId/?token=$accessToken';
    _channel = WebSocketChannel.connect(Uri.parse(url));

    _channel!.stream.listen(
      (raw) {
        if (_controller.isClosed) return;
        try {
          final data = json.decode(raw as String) as Map<String, dynamic>;
          final event = _parse(data);
          if (event != null) _controller.add(event);
        } catch (_) {}
      },
      onError: (e) {
        if (!_controller.isClosed) _controller.add(ErrorEvent(e.toString()));
      },
      onDone: () {
        if (!_controller.isClosed) {
          _controller.add(ConnectionClosedEvent(_channel?.closeCode));
        }
      },
    );
  }

  void sendAnswer({
    required String questionId,
    required String answer,
  }) {
    if (_controller.isClosed || _channel == null) return;
    _channel!.sink.add(json.encode({
      'type':        'answer',
      'question_id': questionId,
      'answer':      answer,
    }));
  }

  void sendStartGame() {
    if (_controller.isClosed || _channel == null) return;
    _channel!.sink.add(json.encode({'type': 'start_game'}));
  }

  void sendRevealNow() {
    if (_controller.isClosed || _channel == null) return;
    _channel!.sink.add(json.encode({'type': 'reveal_now'}));
  }

  void sendNextQuestion() {
    if (_controller.isClosed || _channel == null) return;
    _channel!.sink.add(json.encode({'type': 'next_question'}));
  }

  void sendEndGame() {
    if (_controller.isClosed || _channel == null) return;
    _channel!.sink.add(json.encode({'type': 'end_game'}));
  }

  void dispose() {
    _channel?.sink.close();
    _controller.close();
  }

  ChallengeEvent? _parse(Map<String, dynamic> data) {
    List<ParticipantStanding> parseParticipants(dynamic list) =>
        ((list as List?) ?? [])
            .map((e) => ParticipantStanding.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();

    switch (data['type']) {
      case 'challenge_state':
        return ChallengeStateEvent(
          status:          data['status'] as String? ?? 'pending',
          quizId:          data['quiz_id']?.toString() ?? '',
          quizTitle:       data['quiz_title'] as String? ?? '',
          className:       data['class_name'] as String? ?? '',
          questionCount:   (data['question_count'] as num?)?.toInt() ?? 0,
          durationMinutes: (data['duration_minutes'] as num?)?.toInt() ?? 10,
          participants:    parseParticipants(data['participants']),
        );
      case 'standings':
        return StandingsEvent(parseParticipants(data['participants']));
      case 'challenge_cancelled':
        return ChallengeCancelledEvent();
      case 'question':
        return QuestionEvent(
          index:        (data['index'] as num).toInt(),
          total:        (data['total'] as num).toInt(),
          questionId:   data['question_id'] as String,
          prompt:       data['prompt'] as String,
          options:      (data['options'] as List?)?.map((e) => e.toString()).toList(),
          questionType: data['question_type'] as String,
          timeout:      (data['timeout'] as num).toInt(),
        );
      case 'answer_received':
        return AnswerReceivedEvent(
          questionId:    data['question_id'] as String,
          answeredCount: (data['answered_count'] as num?)?.toInt() ?? 0,
          totalPlayers:  (data['total_players'] as num?)?.toInt() ?? 0,
        );
      case 'answer_progress':
        final rawCounts = (data['option_counts'] as Map?) ?? {};
        final parsedCounts = <String, int>{};
        rawCounts.forEach((k, v) {
          parsedCounts[k.toString().toLowerCase()] = (v as num?)?.toInt() ?? 0;
        });
        return AnswerProgressEvent(
          answeredCount: (data['answered_count'] as num?)?.toInt() ?? 0,
          totalPlayers:  (data['total_players'] as num?)?.toInt() ?? 0,
          answeredIds:   ((data['answered_ids'] as List?) ?? [])
              .map((e) => e.toString())
              .toSet(),
          optionCounts:  parsedCounts,
        );
      case 'question_reveal':
        final rawResults = (data['results'] as Map?) ?? {};
        final parsedResults = <String, StudentRevealResult>{};
        rawResults.forEach((k, v) {
          if (v is Map) {
            parsedResults[k.toString()] =
                StudentRevealResult.fromJson(Map<String, dynamic>.from(v));
          }
        });
        return QuestionRevealEvent(
          index:         (data['index'] as num).toInt(),
          total:         (data['total'] as num).toInt(),
          questionId:    data['question_id'] as String,
          prompt:        data['prompt'] as String,
          options:       (data['options'] as List?)?.map((e) => e.toString()).toList(),
          questionType:  data['question_type'] as String,
          correctAnswer: data['correct_answer'] as String? ?? '',
          participants:  parseParticipants(data['participants']),
          results:       parsedResults,
        );
      case 'score_update':
        return ScoreUpdateEvent(parseParticipants(data['participants']));
      case 'game_over':
        return GameOverEvent(parseParticipants(data['participants']));
      case 'error':
        return ErrorEvent(data['message'] as String? ?? 'Unknown error');
      default:
        return null;
    }
  }
}

final challengeSocketProvider = Provider.autoDispose<ChallengeSocketService>((ref) {
  final service = ChallengeSocketService();
  ref.onDispose(service.dispose);
  return service;
});
