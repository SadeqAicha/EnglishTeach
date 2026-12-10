import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Modern gradient banner for a live or pending challenge.
///
/// Reused on the class page (teacher/student) and the Challenges screen.
class ActiveChallengeBanner extends StatelessWidget {
  final Map<String, dynamic> challenge;
  final bool isTeacher;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  const ActiveChallengeBanner({
    super.key,
    required this.challenge,
    required this.isTeacher,
    this.margin = const EdgeInsets.fromLTRB(16, 10, 16, 2),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final quizTitle = challenge['quiz_title'] as String? ??
        (challenge['quiz'] as Map?)?['title'] as String? ??
        'Quiz Challenge';
    final className = challenge['class_name'] as String? ?? '';
    final participantCount = (challenge['participant_count'] as num?)?.toInt() ?? 0;
    final status = challenge['status'] as String? ?? 'active';
    final isPending = status == 'pending';
    final challengeId = challenge['id']?.toString() ?? '';

    final actionLabel = isTeacher
        ? (isPending ? 'Tap to prepare' : 'Tap to monitor')
        : (isPending ? 'Tap to join lobby' : 'Tap to join now');

    final subtitleParts = <String>[
      if (className.isNotEmpty) className,
      if (participantCount > 0) '$participantCount joined',
      actionLabel,
    ];

    return GestureDetector(
      onTap: onTap ??
          () {
            if (challengeId.isEmpty) return;
            context.push(
              isTeacher
                  ? '/teacher/challenges/$challengeId/monitor'
                  : '/challenges/$challengeId/duel',
            );
          },
      child: Container(
        margin: margin,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: isPending
                ? const [Color(0xFF6366F1), Color(0xFF8B5CF6)]
                : const [Color(0xFFEF4444), Color(0xFFF97316)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: (isPending
                      ? const Color(0xFF6366F1)
                      : const Color(0xFFEF4444))
                  .withAlpha(70),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: CustomPaint(painter: _ChallengeBannerPattern()),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.white.withAlpha(30),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isPending ? Icons.hourglass_top_rounded : Icons.bolt_rounded,
                      color: Colors.white,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(35),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            isPending ? '⏳ STARTING SOON' : '🔴 LIVE NOW',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          quizTitle,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            height: 1.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitleParts.join(' • '),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: Colors.white70,
                    size: 14,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChallengeBannerPattern extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withAlpha(18)
      ..style = PaintingStyle.fill;
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(
        Offset(
          size.width - 20 - i * 30.0,
          size.height / 2 + (i % 2 == 0 ? -10 : 10),
        ),
        18 + i * 6.0,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Sleek, modern live challenge indicator used inside homepage class cards.
class ClassChallengePill extends StatelessWidget {
  final bool isLive;
  final String quizTitle;

  const ClassChallengePill({
    super.key,
    required this.isLive,
    required this.quizTitle,
  });

  @override
  Widget build(BuildContext context) {
    final accent = isLive ? const Color(0xFFEF4444) : const Color(0xFF6366F1);
    final bg = isLive ? const Color(0xFFFEF2F2) : const Color(0xFFEEF2FF);
    final border = isLive ? const Color(0xFFFECACA) : const Color(0xFFC7D2FE);
    final textCol = isLive ? const Color(0xFF991B1B) : const Color(0xFF3730A3);

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 165),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: accent.withAlpha(110),
                      blurRadius: 5,
                      spreadRadius: 1,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 5),
              Text(
                isLive ? 'LIVE' : 'SOON',
                style: TextStyle(
                  color: accent,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(width: 5),
              Container(width: 1, height: 10, color: border),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  quizTitle,
                  style: TextStyle(
                    color: textCol,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
