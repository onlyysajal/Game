import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../theme/arcade_theme.dart';
import '../theme/game_themes.dart';

/// Smoothly animated ambient background with per-game colors, patterns & lite-mode adaptation.
class AmbientBackdrop extends StatefulWidget {
  const AmbientBackdrop({
    super.key,
    required this.child,
    this.primaryGlow = ArcadeColors.cyan,
    this.secondaryGlow = ArcadeColors.magenta,
    this.bgTop = ArcadeColors.bgDeep,
    this.bgBottom = const Color(0xFF0A0F20),
    this.patternStyle = GamePatternStyle.circuitGrid,
    this.patternAngle = 0.0,
    this.animate = true,
  });

  final Widget child;
  final Color primaryGlow;
  final Color secondaryGlow;
  final Color bgTop;
  final Color bgBottom;
  final GamePatternStyle patternStyle;
  final double patternAngle;
  final bool animate;

  @override
  State<AmbientBackdrop> createState() => _AmbientBackdropState();
}

class _AmbientBackdropState extends State<AmbientBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    );
    if (widget.animate) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant AmbientBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.animate != oldWidget.animate) {
      if (widget.animate) {
        _controller.repeat(reverse: true);
      } else {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[widget.bgTop, widget.bgBottom],
            ),
          ),
        ),
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              return TweenAnimationBuilder<Color?>(
                tween: ColorTween(end: widget.primaryGlow),
                duration: const Duration(milliseconds: 360),
                builder: (context, activePrimary, _) {
                  return CustomPaint(
                    painter: _BackdropPainter(
                      progress: widget.animate ? _controller.value : 0.25,
                      primaryGlow: activePrimary ?? widget.primaryGlow,
                      secondaryGlow: widget.secondaryGlow,
                      patternStyle: widget.patternStyle,
                      patternAngle: widget.patternAngle,
                    ),
                    size: Size.infinite,
                  );
                },
              );
            },
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({
    required this.progress,
    required this.primaryGlow,
    required this.secondaryGlow,
    required this.patternStyle,
    required this.patternAngle,
  });

  final double progress;
  final Color primaryGlow;
  final Color secondaryGlow;
  final GamePatternStyle patternStyle;
  final double patternAngle;

  @override
  void paint(Canvas canvas, Size size) {
    final angle = progress * math.pi * 2;
    final topCenter = Offset(
      size.width * (0.22 + 0.1 * math.cos(angle)),
      size.height * (0.14 + 0.05 * math.sin(angle)),
    );
    final bottomCenter = Offset(
      size.width * (0.78 - 0.1 * math.cos(angle)),
      size.height * (0.86 - 0.05 * math.sin(angle)),
    );

    final radius = math.max(size.width, size.height) * 0.56;

    canvas.drawCircle(
      topCenter,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            primaryGlow.withValues(alpha: 0.18),
            primaryGlow.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: topCenter, radius: radius)),
    );

    canvas.drawCircle(
      bottomCenter,
      radius,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            secondaryGlow.withValues(alpha: 0.14),
            secondaryGlow.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: bottomCenter, radius: radius)),
    );

    _paintPattern(canvas, size);
  }

  void _paintPattern(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = primaryGlow.withValues(alpha: 0.055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    switch (patternStyle) {
      case GamePatternStyle.hexMesh:
        const step = 46.0;
        for (double y = 0; y < size.height + step; y += step * 0.85) {
          final offset = ((y ~/ (step * 0.85)).isOdd) ? step * 0.5 : 0.0;
          for (double x = -step; x < size.width + step; x += step) {
            canvas.drawCircle(Offset(x + offset, y), 10, linePaint);
          }
        }
      case GamePatternStyle.starfield:
        final dot = Paint()..color = Colors.white.withValues(alpha: 0.06);
        for (int i = 0; i < 42; i++) {
          final px = ((i * 73 + 19) % 100) / 100.0 * size.width;
          final py = ((i * 41 + 7) % 100) / 100.0 * size.height;
          canvas.drawCircle(Offset(px, py), (i % 3) * 0.6 + 0.8, dot);
        }
      case GamePatternStyle.circuitGrid:
      case GamePatternStyle.pixelMatrix:
        const step = 42.0;
        for (double x = 20; x < size.width; x += step) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
        }
        for (double y = 20; y < size.height; y += step) {
          canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
        }
      case GamePatternStyle.rippleRings:
      case GamePatternStyle.pitchLines:
        final center = Offset(size.width / 2, size.height / 2);
        for (int i = 1; i <= 5; i++) {
          canvas.drawCircle(center, i * 74.0, linePaint);
        }
      case GamePatternStyle.diagonalBands:
      case GamePatternStyle.cardDiamonds:
        const step = 54.0;
        for (double x = -size.height; x < size.width + size.height; x += step) {
          canvas.drawLine(
            Offset(x, 0),
            Offset(x + size.height * 0.5, size.height),
            linePaint,
          );
        }
      case GamePatternStyle.tribalDots:
      case GamePatternStyle.auroraWaves:
        final dotPaint = Paint()..color = secondaryGlow.withValues(alpha: 0.06);
        const step = 34.0;
        for (double x = 16; x < size.width; x += step) {
          for (double y = 16; y < size.height; y += step) {
            canvas.drawCircle(Offset(x, y), 1.3, dotPaint);
          }
        }
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primaryGlow != primaryGlow ||
        oldDelegate.secondaryGlow != secondaryGlow ||
        oldDelegate.patternStyle != patternStyle;
  }
}
