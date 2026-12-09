import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../theme/arcade_theme.dart';

/// Futuristic hexagonal cyber-crest logo for CYBUS.
class CybusLogo extends StatelessWidget {
  const CybusLogo({
    super.key,
    this.size = 44,
    this.showWordmark = true,
    this.subtitle,
  });

  final double size;
  final bool showWordmark;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final emblem = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            ArcadeColors.cyan,
            ArcadeColors.violet,
            ArcadeColors.magenta,
          ],
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: ArcadeColors.cyan.withValues(alpha: 0.35),
            blurRadius: 16,
            spreadRadius: 1,
          ),
          BoxShadow(
            color: ArcadeColors.magenta.withValues(alpha: 0.22),
            blurRadius: 20,
            offset: const Offset(4, 4),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _CybusCrestPainter(),
      ),
    );

    if (!showWordmark) return emblem;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        emblem,
        const SizedBox(width: 12),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: <Color>[
                    ArcadeColors.textPrimary,
                    ArcadeColors.cyan,
                    ArcadeColors.magenta,
                  ],
                ).createShader(bounds),
                child: const Text(
                  'CYBUS',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2.2,
                    height: 1.05,
                  ),
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ArcadeColors.textSecondary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CybusCrestPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.33;

    // Inner dark hexagon
    final hex = Path();
    for (int i = 0; i < 6; i++) {
      final a = -math.pi / 2 + i * (math.pi / 3);
      final pt = c + Offset(math.cos(a) * r, math.sin(a) * r);
      if (i == 0) {
        hex.moveTo(pt.dx, pt.dy);
      } else {
        hex.lineTo(pt.dx, pt.dy);
      }
    }
    hex.close();

    canvas.drawPath(
      hex,
      Paint()..color = ArcadeColors.bgDeep.withValues(alpha: 0.72),
    );
    canvas.drawPath(
      hex,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8,
    );

    // Stylized C + lightning core
    final arcRect = Rect.fromCircle(center: c, radius: r * 0.56);
    canvas.drawArc(
      arcRect,
      0.55,
      math.pi * 1.45,
      false,
      Paint()
        ..color = ArcadeColors.cyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.4, size.width * 0.075)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      c + Offset(r * 0.25, 0),
      math.max(2.0, size.width * 0.065),
      Paint()..color = ArcadeColors.amber,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// 12 bespoke vector cyber-gaming avatars for player profile customization.
class CybusAvatar extends StatelessWidget {
  const CybusAvatar({
    super.key,
    required this.avatarId,
    this.size = 48,
    this.ringColor,
  });

  final int avatarId;
  final double size;
  final Color? ringColor;

  static const List<String> avatarNames = <String>[
    'Nexus',
    'Valkyrie',
    'Pulse',
    'Volt',
    'Nova',
    'Specter',
    'Titan',
    'Blaze',
    'Orbit',
    'Viper',
    'Aegis',
    'Apex',
  ];

  static const List<List<Color>> _palettes = <List<Color>>[
    <Color>[ArcadeColors.cyan, ArcadeColors.electricBlue],
    <Color>[ArcadeColors.magenta, ArcadeColors.violet],
    <Color>[ArcadeColors.emerald, ArcadeColors.cyan],
    <Color>[ArcadeColors.amber, ArcadeColors.coral],
    <Color>[ArcadeColors.violet, ArcadeColors.cyan],
    <Color>[ArcadeColors.coral, ArcadeColors.magenta],
    <Color>[ArcadeColors.electricBlue, ArcadeColors.emerald],
    <Color>[ArcadeColors.gold, ArcadeColors.magenta],
    <Color>[ArcadeColors.cyan, ArcadeColors.emerald],
    <Color>[ArcadeColors.coral, ArcadeColors.amber],
    <Color>[ArcadeColors.violet, ArcadeColors.amber],
    <Color>[ArcadeColors.magenta, ArcadeColors.cyan],
  ];

  @override
  Widget build(BuildContext context) {
    final idx = avatarId.abs() % _palettes.length;
    final palette = _palettes[idx];
    final border = ringColor ?? palette[0];

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            palette[0].withValues(alpha: 0.35),
            palette[1].withValues(alpha: 0.2),
          ],
        ),
        border: Border.all(color: border.withValues(alpha: 0.85), width: 1.8),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: border.withValues(alpha: 0.25),
            blurRadius: 12,
          ),
        ],
      ),
      child: CustomPaint(
        painter: _CybusAvatarPainter(
          avatarIndex: idx,
          primary: palette[0],
          secondary: palette[1],
        ),
      ),
    );
  }
}

class _CybusAvatarPainter extends CustomPainter {
  _CybusAvatarPainter({
    required this.avatarIndex,
    required this.primary,
    required this.secondary,
  });

  final int avatarIndex;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.28;
    final stroke = Paint()
      ..color = Colors.white.withValues(alpha: 0.92)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.6, size.width * 0.045)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()..color = primary;
    final visor = Paint()..color = secondary;

    // Cyber helmet silhouette
    final head = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: r * 1.65, height: r * 1.75),
      Radius.circular(r * 0.65),
    );
    canvas.drawRRect(head, Paint()..color = ArcadeColors.bgDeep.withValues(alpha: 0.72));
    canvas.drawRRect(head, stroke);

    // Distinct visor/emblem per avatar ID
    switch (avatarIndex % 4) {
      case 0:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
                center: c + Offset(0, -r * 0.1),
                width: r * 1.2,
                height: r * 0.42),
            Radius.circular(r * 0.2),
          ),
          fill,
        );
      case 1:
        canvas.drawCircle(c + Offset(-r * 0.34, -r * 0.08), r * 0.18, fill);
        canvas.drawCircle(c + Offset(r * 0.34, -r * 0.08), r * 0.18, visor);
      case 2:
        final path = Path()
          ..moveTo(c.dx - r * 0.55, c.dy - r * 0.15)
          ..lineTo(c.dx, c.dy + r * 0.12)
          ..lineTo(c.dx + r * 0.55, c.dy - r * 0.15);
        canvas.drawPath(
          path,
          Paint()
            ..color = primary
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(2.2, size.width * 0.07)
            ..strokeCap = StrokeCap.round,
        );
      default:
        canvas.drawPolygonOrDiamond(c + Offset(0, -r * 0.08), r * 0.42, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _CybusAvatarPainter oldDelegate) =>
      oldDelegate.avatarIndex != avatarIndex;
}

extension on Canvas {
  void drawPolygonOrDiamond(Offset c, double r, Paint p) {
    final path = Path()
      ..moveTo(c.dx, c.dy - r * 0.65)
      ..lineTo(c.dx + r * 0.85, c.dy)
      ..lineTo(c.dx, c.dy + r * 0.65)
      ..lineTo(c.dx - r * 0.85, c.dy)
      ..close();
    drawPath(path, p);
  }
}

/// Adaptive glassmorphism container that scales cleanly for low-end / lite mode.
class CybusGlassCard extends StatelessWidget {
  const CybusGlassCard({
    super.key,
    required this.child,
    this.accentColor = ArcadeColors.cyan,
    this.secondaryColor,
    this.borderRadius = 22,
    this.padding = const EdgeInsets.all(16),
    this.enableBlur = true,
    this.gradient,
  });

  final Widget child;
  final Color accentColor;
  final Color? secondaryColor;
  final double borderRadius;
  final EdgeInsetsGeometry padding;
  final bool enableBlur;
  final Gradient? gradient;

  @override
  Widget build(BuildContext context) {
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        gradient: gradient ??
            LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                accentColor.withValues(alpha: 0.14),
                ArcadeColors.bgSurface.withValues(alpha: enableBlur ? 0.78 : 0.94),
                (secondaryColor ?? ArcadeColors.bgElevated)
                    .withValues(alpha: 0.22),
              ],
            ),
        border: Border.all(
          color: accentColor.withValues(alpha: 0.42),
          width: 1.3,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accentColor.withValues(alpha: 0.12),
            blurRadius: enableBlur ? 20 : 10,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    if (!enableBlur) return content;

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: content,
      ),
    );
  }
}

/// Animated CYBUS splash screen shown briefly on cold startup.
class CybusSplashScreen extends StatefulWidget {
  const CybusSplashScreen({
    super.key,
    required this.onComplete,
  });

  final VoidCallback onComplete;

  @override
  State<CybusSplashScreen> createState() => _CybusSplashScreenState();
}

class _CybusSplashScreenState extends State<CybusSplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    )..forward();
    Future<void>.delayed(const Duration(milliseconds: 1300), () {
      if (mounted) widget.onComplete();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onComplete,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                Color(0xFF050712),
                Color(0xFF0E1535),
                Color(0xFF1A0E32),
              ],
            ),
          ),
          child: Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final scale = Curves.easeOutBack
                    .transform((_controller.value * 1.4).clamp(0.0, 1.0));
                final opacity =
                    Curves.easeOut.transform(_controller.value.clamp(0.0, 1.0));
                return Opacity(
                  opacity: opacity,
                  child: Transform.scale(
                    scale: 0.78 + 0.22 * scale,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const CybusLogo(size: 88, showWordmark: false),
                        const SizedBox(height: 22),
                        ShaderMask(
                          shaderCallback: (bounds) => const LinearGradient(
                            colors: <Color>[
                              ArcadeColors.cyan,
                              Colors.white,
                              ArcadeColors.magenta,
                            ],
                          ).createShader(bounds),
                          child: const Text(
                            'CYBUS',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 38,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'NEXT-GEN OFFLINE GAMING PLATFORM',
                          style: TextStyle(
                            color: ArcadeColors.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 2.0,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
