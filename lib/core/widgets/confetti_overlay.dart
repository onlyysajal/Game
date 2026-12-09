import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/arcade_theme.dart';
import 'arcade_button.dart';

class _Particle {
  _Particle({
    required this.x,
    required this.vx,
    required this.vy,
    required this.size,
    required this.rotationSpeed,
    required this.color,
  });

  final double x;
  final double vx;
  final double vy;
  final double size;
  final double rotationSpeed;
  final Color color;
}

/// Animated confetti particle burst + match-over dialog overlay.
class VictoryOverlay extends StatefulWidget {
  const VictoryOverlay({
    super.key,
    required this.winnerIndex,
    required this.vsBot,
    required this.playerCount,
    required this.scores,
    required this.summary,
    required this.onRematch,
    required this.onExit,
    required this.onInspectBoard,
    this.onChangeMode,
    this.playerNames = const <String>[],
    this.isNewHighScore = false,
    this.hapticsEnabled = true,
  });

  /// Null indicates a draw.
  final int? winnerIndex;
  final bool vsBot;
  final int playerCount;
  final List<int> scores;
  final String summary;
  final VoidCallback onRematch;
  final VoidCallback onExit;
  final VoidCallback onInspectBoard;
  final VoidCallback? onChangeMode;
  final List<String> playerNames;
  final bool isNewHighScore;
  final bool hapticsEnabled;

  @override
  State<VictoryOverlay> createState() => _VictoryOverlayState();
}

class _VictoryOverlayState extends State<VictoryOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_Particle> _particles;

  @override
  void initState() {
    super.initState();
    final rng = math.Random(42);
    _particles = List<_Particle>.generate(68, (i) {
      return _Particle(
        x: rng.nextDouble(),
        vx: (rng.nextDouble() - 0.5) * 0.45,
        vy: 0.45 + rng.nextDouble() * 0.75,
        size: 5 + rng.nextDouble() * 6,
        rotationSpeed: (rng.nextDouble() - 0.5) * 10,
        color: ArcadeColors.playerColors[i % ArcadeColors.playerColors.length],
      );
    });
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String _nameFor(int i) {
    if (widget.vsBot && i > 0) {
      return widget.playerCount <= 2 ? 'Arcade Bot' : 'Bot $i';
    }
    if (i < widget.playerNames.length &&
        widget.playerNames[i].trim().isNotEmpty) {
      return widget.playerNames[i].trim();
    }
    return ArcadeColors.playerName(i, isBot: widget.vsBot);
  }

  @override
  Widget build(BuildContext context) {
    final isDraw = widget.winnerIndex == null;
    final accent = isDraw
        ? ArcadeColors.amber
        : ArcadeColors.playerColor(
            widget.winnerIndex! % ArcadeColors.playerColors.length);
    final title = isDraw
        ? 'DRAW MATCH!'
        : '${_nameFor(widget.winnerIndex!).toUpperCase()} WINS!';

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        GestureDetector(
          onTap: widget.onInspectBoard,
          child: Container(color: Colors.black.withValues(alpha: 0.68)),
        ),
        if (!isDraw)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                return CustomPaint(
                  painter: _ConfettiPainter(
                    particles: _particles,
                    t: _controller.value,
                  ),
                  size: Size.infinite,
                );
              },
            ),
          ),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.86, end: 1.0),
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                builder: (context, scale, child) {
                  return Transform.scale(scale: scale, child: child);
                },
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: ArcadeColors.bgSurface,
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.55),
                      width: 1.6,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: accent.withValues(alpha: 0.28),
                        blurRadius: 34,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: accent.withValues(alpha: 0.16),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.6),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          isDraw
                              ? Icons.balance_rounded
                              : Icons.emoji_events_rounded,
                          color: accent,
                          size: 34,
                        ),
                      ),
                      if (widget.isNewHighScore) ...<Widget>[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: ArcadeColors.amber.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: ArcadeColors.amber),
                          ),
                          child: const Text(
                            'NEW HIGH SCORE!',
                            style: TextStyle(
                              color: ArcadeColors.amber,
                              fontSize: 11,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      Text(
                        title,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: accent,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.summary,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: ArcadeColors.textSecondary,
                          fontSize: 13.5,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: List<Widget>.generate(
                          widget.playerCount.clamp(1, 4),
                          (i) {
                            final color = ArcadeColors.playerColor(
                                i % ArcadeColors.playerColors.length);
                            final score =
                                i < widget.scores.length ? widget.scores[i] : 0;
                            final isWin = widget.winnerIndex == i;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    color.withValues(alpha: isWin ? 0.2 : 0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: color.withValues(
                                      alpha: isWin ? 0.8 : 0.3),
                                ),
                              ),
                              child: Text(
                                '${_nameFor(i)}: $score',
                                style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: double.infinity,
                        child: ArcadeButton(
                          label: 'PLAY AGAIN',
                          icon: Icons.replay_rounded,
                          color: accent,
                          hapticsEnabled: widget.hapticsEnabled,
                          onPressed: widget.onRematch,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          if (widget.onChangeMode != null) ...<Widget>[
                            Expanded(
                              child: ArcadeButton(
                                label: 'MODE',
                                icon: Icons.tune_rounded,
                                color: ArcadeColors.cyan,
                                outlined: true,
                                compact: true,
                                hapticsEnabled: widget.hapticsEnabled,
                                onPressed: widget.onChangeMode,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Expanded(
                            child: ArcadeButton(
                              label: 'ALL GAMES',
                              icon: Icons.grid_view_rounded,
                              color: ArcadeColors.textSecondary,
                              outlined: true,
                              compact: true,
                              hapticsEnabled: widget.hapticsEnabled,
                              onPressed: widget.onExit,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: widget.onInspectBoard,
                        child: const Text(
                          'Inspect Final Board',
                          style: TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  _ConfettiPainter({required this.particles, required this.t});

  final List<_Particle> particles;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1.0 - (t - 0.72).clamp(0.0, 0.28) / 0.28).clamp(0.0, 1.0);
    if (fade <= 0) return;

    for (final p in particles) {
      final px = (p.x + p.vx * t) * size.width;
      final py = (-0.08 + p.vy * t * 1.15) * size.height;
      if (py > size.height + 20) continue;

      final paint = Paint()..color = p.color.withValues(alpha: fade * 0.9);
      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(p.rotationSpeed * t);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: p.size,
            height: p.size * 0.56,
          ),
          const Radius.circular(1.5),
        ),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) =>
      oldDelegate.t != t;
}
