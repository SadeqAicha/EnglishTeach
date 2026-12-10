import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

enum AiGenerationKind { quiz, lesson }

/// Clean, animated overlay shown while AI generates a quiz or lesson.
class AiGenerationOverlay extends StatefulWidget {
  final AiGenerationKind kind;
  final String? topic;
  final String? badgeText;

  const AiGenerationOverlay({
    super.key,
    required this.kind,
    this.topic,
    this.badgeText,
  });

  @override
  State<AiGenerationOverlay> createState() => _AiGenerationOverlayState();
}

class _AiGenerationOverlayState extends State<AiGenerationOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _spinCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _entryCtrl;
  Timer? _stepTimer;
  int _activeStep = 0;

  List<String> get _steps => widget.kind == AiGenerationKind.quiz
      ? const [
          'Analyzing topic & level…',
          'Crafting questions…',
          'Balancing answer choices…',
          'Finalizing your quiz…',
        ]
      : const [
          'Understanding your topic…',
          'Organizing lesson structure…',
          'Writing clear content…',
          'Finalizing lesson blocks…',
        ];

  @override
  void initState() {
    super.initState();
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 5),
    )..repeat();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _entryCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..forward();

    _stepTimer = Timer.periodic(const Duration(milliseconds: 2200), (_) {
      if (!mounted) return;
      if (_activeStep < _steps.length - 1) {
        setState(() => _activeStep++);
      }
    });
  }

  @override
  void dispose() {
    _stepTimer?.cancel();
    _spinCtrl.dispose();
    _pulseCtrl.dispose();
    _entryCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isQuiz = widget.kind == AiGenerationKind.quiz;
    final title = isQuiz ? 'Generating your quiz' : 'Crafting your lesson';
    final steps = _steps;
    final meta = [
      if ((widget.badgeText ?? '').trim().isNotEmpty) widget.badgeText!.trim(),
      if ((widget.topic ?? '').trim().isNotEmpty) widget.topic!.trim(),
    ].join(' · ');

    return FadeTransition(
      opacity: CurvedAnimation(parent: _entryCtrl, curve: Curves.easeOut),
      child: Material(
        color: Colors.transparent,
        child: Stack(
          fit: StackFit.expand,
          children: [
            BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      const Color(0xFF0B1F3A).withAlpha(224),
                      const Color(0xFF1E3A8A).withAlpha(218),
                      const Color(0xFF1D4ED8).withAlpha(205),
                    ],
                  ),
                ),
              ),
            ),

            // Subtle ambient sparkles
            AnimatedBuilder(
              animation: _spinCtrl,
              builder: (_, __) => CustomPaint(
                painter: _SparklesPainter(progress: _spinCtrl.value),
              ),
            ),

            // Clean centered card
            Center(
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.92, end: 1.0).animate(
                  CurvedAnimation(
                      parent: _entryCtrl, curve: Curves.easeOutBack),
                ),
                child: Container(
                  width: 320,
                  margin: const EdgeInsets.symmetric(horizontal: 24),
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1D4ED8).withAlpha(90),
                        blurRadius: 36,
                        offset: const Offset(0, 16),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Single focal AI Orb
                      SizedBox(
                        width: 104,
                        height: 104,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            ScaleTransition(
                              scale: Tween<double>(begin: 0.9, end: 1.15)
                                  .animate(CurvedAnimation(
                                parent: _pulseCtrl,
                                curve: Curves.easeInOut,
                              )),
                              child: Container(
                                width: 92,
                                height: 92,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: AppTheme.primary.withAlpha(26),
                                ),
                              ),
                            ),
                            RotationTransition(
                              turns: _spinCtrl,
                              child: CustomPaint(
                                size: const Size(86, 86),
                                painter: _OrbitRingPainter(),
                              ),
                            ),
                            Container(
                              width: 64,
                              height: 64,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color(0xFF38BDF8),
                                    Color(0xFF2563EB),
                                    Color(0xFF1E3A8A),
                                  ],
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.primary.withAlpha(110),
                                    blurRadius: 16,
                                    offset: const Offset(0, 6),
                                  ),
                                ],
                              ),
                              child: ScaleTransition(
                                scale: Tween<double>(begin: 0.92, end: 1.08)
                                    .animate(CurvedAnimation(
                                  parent: _pulseCtrl,
                                  curve: Curves.easeInOut,
                                )),
                                child: Icon(
                                  isQuiz
                                      ? Icons.auto_awesome_rounded
                                      : Icons.auto_fix_high_rounded,
                                  color: Colors.white,
                                  size: 30,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Title
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.primaryDark,
                          letterSpacing: -0.3,
                        ),
                      ),

                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppTheme.secondary,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: AppTheme.border),
                          ),
                          child: Text(
                            meta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.primaryDark,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),

                      // Single animated status line
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder: (child, anim) => FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.25),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        ),
                        child: Text(
                          steps[_activeStep],
                          key: ValueKey(_activeStep),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.mutedForeground,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Minimal step indicator dots
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: List.generate(steps.length, (i) {
                          final active = i == _activeStep;
                          final done = i < _activeStep;
                          return AnimatedContainer(
                            duration: const Duration(milliseconds: 280),
                            margin: const EdgeInsets.symmetric(horizontal: 4),
                            width: active ? 22 : 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: active
                                  ? AppTheme.primary
                                  : done
                                      ? AppTheme.primary.withAlpha(110)
                                      : AppTheme.border,
                              borderRadius: BorderRadius.circular(8),
                            ),
                          );
                        }),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrbitRingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        colors: [
          Color(0x003B82C4),
          Color(0xFF38BDF8),
          Color(0xFF2563EB),
          Color(0x003B82C4),
        ],
      ).createShader(rect);

    canvas.drawArc(rect.deflate(2), 0, math.pi * 1.45, false, paint);
    canvas.drawArc(rect.deflate(2), math.pi * 1.65, math.pi * 0.22, false, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SparklesPainter extends CustomPainter {
  final double progress;
  _SparklesPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    const pts = [
      Offset(0.14, 0.18),
      Offset(0.84, 0.15),
      Offset(0.18, 0.78),
      Offset(0.86, 0.80),
      Offset(0.50, 0.10),
      Offset(0.10, 0.48),
      Offset(0.90, 0.46),
    ];
    for (int i = 0; i < pts.length; i++) {
      final phase = (progress + i * 0.14) % 1.0;
      final dy = math.sin(phase * math.pi * 2) * 10;
      final r = 2.0 + math.sin(phase * math.pi) * 2.5;
      final center = Offset(pts[i].dx * size.width, pts[i].dy * size.height + dy);
      paint.color = Colors.white.withAlpha((40 + 70 * math.sin(phase * math.pi)).round());
      canvas.drawCircle(center, r, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SparklesPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
